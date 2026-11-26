# frozen_string_literal: true

require "ferrum"
require "json"
require "securerandom"
require "uri"

module FetchUtil
  class Browser
    autoload :FeedMaterialization, "fetch_util/browser/feed_materialization"
    autoload :InteractionHelpers, "fetch_util/browser/interaction_helpers"
    autoload :Lifecycle, "fetch_util/browser/lifecycle"
    autoload :Navigation, "fetch_util/browser/navigation"
    autoload :SiteStabilization, "fetch_util/browser/site_stabilization"
    autoload :Stabilization, "fetch_util/browser/stabilization"

    include FeedMaterialization
    include InteractionHelpers
    include Lifecycle
    include Navigation
    include SiteStabilization
    include Stabilization

    # Prefer full Chromium over `headless_shell`: the full browser stays closer
    # to standard Chromium behavior and exposes APIs that some sites expect,
    # which improves extraction consistency. `headless_shell` diverges more
    # often and can change page behavior in ways that degrade extraction.
    BROWSER_CANDIDATES = [
      "/usr/bin/chromium-browser",
      "/usr/bin/chromium",
      "/usr/bin/google-chrome",
      "/usr/lib64/chromium-browser/headless_shell"
    ].freeze

    DEFAULT_VIEWPORT = { width: 1366, height: 900 }.freeze
    DEFAULT_USER_AGENT = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 " \
                         "(KHTML, like Gecko) Chrome/136.0.0.0 Safari/537.36"
    DEFAULT_ACCEPT_LANGUAGE = "en-US,en;q=0.9"
    SHADOW_ROOT_ACCESS_TOKEN = SecureRandom.hex(32).freeze
    SHADOW_ROOT_READER_PROPERTY = "__fetchUtilClosedShadowRootReaderV1_#{SecureRandom.hex(16)}".freeze
    SOCIAL_LOGIN_PHASE_WAIT = 0.3
    POST_CONSENT_IDLE_TIMEOUT = 3.0
    CONTENT_READY_MIN_LENGTH = 200
    SPA_HYDRATION_TIMEOUT = 2.0
    SPA_HYDRATION_POLL = 0.15
    PRE_EXTRACTION_SETTLE_WAIT = 0.25
    HEAVY_SCRIPT_COUNT_THRESHOLD = 20
    NAVIGATION_MAX_RETRIES = 2
    NAVIGATION_RETRY_WAIT = 2.0

    def initialize(timeout: 20, wait: 0.75, wait_for_idle: true, idle_duration: 0.35,
                   viewport: DEFAULT_VIEWPORT, user_agent: DEFAULT_USER_AGENT,
                   accept_language: DEFAULT_ACCEPT_LANGUAGE, browser_path: nil,
                   browser_options: nil, feed_hydration_timeout: 5, feed_hydration_max_height: 18_000)
      @timeout = positive_timeout(timeout)
      @wait = nonnegative_duration(wait, "wait")
      @wait_for_idle = wait_for_idle
      @idle_duration = nonnegative_duration(idle_duration, "idle_duration")
      @feed_hydration_timeout = nonnegative_duration(feed_hydration_timeout, "feed_hydration_timeout")
      @feed_hydration_max_height = positive_feed_height(feed_hydration_max_height)
      @viewport = DEFAULT_VIEWPORT.merge(symbolize_hash(viewport || {}))
      @user_agent = user_agent.to_s.dup.freeze
      @accept_language = accept_language.to_s.dup.freeze
      @default_headers = {
        "User-Agent" => @user_agent,
        "Accept-Language" => @accept_language
      }.freeze
      selected_browser_path = browser_path || ENV["BROWSER_PATH"] || BROWSER_CANDIDATES.find { |path| File.executable?(path) }
      @browser_path = selected_browser_path&.dup&.freeze
      @full_browser = @browser_path && !@browser_path.include?("headless_shell")
      default_opts = { "no-sandbox": nil }
      # Use newer headless mode with the full browser binary for closer runtime
      # parity with standard Chromium. Also disable Ferrum's
      # `enable-automation` flag to reduce tool-specific browser-state
      # differences during extraction.
      if @full_browser
        default_opts["headless"] = "new"
        default_opts["enable-automation"] = false # override Ferrum default
      end
      merged_options = default_opts.merge(browser_options || {})
      unless merged_options.key?("js-flags") || merged_options.key?(:"js-flags")
        merged_options["js-flags"] = "--optimize-for-size"
      end
      @browser_options = immutable_browser_option(merged_options)
      @navigator_patch = build_navigator_patch
      @ferrum = nil
      @pending_shutdown = nil
      @mutex = Mutex.new
    end

    # Navigate to +url+ in a fresh browser tab, stabilize the page, then yield
    # the +Ferrum::Page+ to the caller. The page is closed after the block
    # returns (or on error), but the underlying Chromium process is kept alive
    # for reuse by subsequent calls.
    def with_page(url, observation: nil, attempt: 1)
      include_attempt = !observation.nil?
      observation ||= PhaseObservation.disabled
      raise BrowserError, "No Chromium browser found. Set BROWSER_PATH or install Chromium." unless @browser_path

      normalized_url = FetchUtil.normalize_url(url)
      ferrum = observation.measure(:browser_launch, attempt: attempt) { ensure_browser }
      page, page_attempt = load_page_with_retry(ferrum, normalized_url, observation: observation, attempt: attempt)
      page_attempt ||= attempt
      if heavy_script_page?(page, loaded_page_url(page, normalized_url))
        observation.measure(:pre_extraction_sleep, attempt: page_attempt) { sleep PRE_EXTRACTION_SETTLE_WAIT }
      end
      include_attempt ? yield(page, page_attempt) : yield(page)
    rescue Ferrum::Error => e
      raise BrowserError, e.message
    ensure
      close_page(page, observation: observation, attempt: page_attempt || attempt, browser: ferrum)
    end

    # Shut down the underlying Chromium process. Safe to call multiple times or
    # when no browser has been started yet. After +quit+, a subsequent
    # +with_page+ call will transparently launch a new process.
    def quit
      @mutex.synchronize do
        browser = @ferrum || @pending_shutdown
        @ferrum = nil
        @pending_shutdown = browser
        shutdown_pending_browser
      end
    end

    private

    def positive_timeout(value)
      timeout = Float(value)
      return timeout if timeout.positive? && timeout.finite?

      raise ArgumentError
    rescue ArgumentError, TypeError
      raise InputError, "timeout must be positive"
    end

    def nonnegative_duration(value, name)
      duration = Float(value)
      return duration if duration >= 0 && duration.finite?

      raise ArgumentError
    rescue ArgumentError, TypeError
      raise InputError, "#{name} must be nonnegative"
    end

    def immutable_browser_option(value, memo = {}.compare_by_identity)
      return memo[value] if memo.key?(value)

      case value
      when String
        memo[value] = value.dup.freeze
      when Array
        owned = []
        memo[value] = owned
        value.each { |item| owned << immutable_browser_option(item, memo) }
        owned.freeze
      when Hash
        owned = {}
        memo[value] = owned
        value.each do |key, item|
          owned[immutable_browser_option(key, memo)] = immutable_browser_option(item, memo)
        end
        owned.freeze
      else
        value
      end
    end

    def host_matches?(url, host)
      normalized_host = FetchUtil.strip_www_host(url)
      normalized_host == host || normalized_host.end_with?(".#{host}")
    end

    def retryable_pending_connections_error?(error)
      error.is_a?(Ferrum::PendingConnectionsError) || error.message.to_s.match?(/pending connections/i)
    end

    def retryable_navigation_error?(error)
      error.is_a?(Ferrum::TimeoutError) || retryable_pending_connections_error?(error)
    end

    def heavy_script_page?(page, url)
      return false if host_matches?(url, "google.com") || host_matches?(url, "youtube.com")

      script_count = page.evaluate("document.scripts ? document.scripts.length : 0")
      script_count = script_count.is_a?(Numeric) ? script_count.to_i : 0
      script_count >= HEAVY_SCRIPT_COUNT_THRESHOLD
    rescue Ferrum::Error
      false
    end

    def loaded_page_url(page, fallback)
      current_url = page.current_url
      current_url.to_s.empty? ? fallback : current_url
    end

    def load_page_with_retry(ferrum, url, observation: nil, attempt: 1)
      observation ||= PhaseObservation.disabled
      retries = 0
      successful = false
      page = nil

      begin
        observation.measure(:setup, attempt: attempt + retries) do
          page = ferrum.create_page
          page.evaluate_on_new_document(navigator_patch) if page.respond_to?(:evaluate_on_new_document)
          page.headers.set(@default_headers)
          page.bypass_csp
        end
        observation.measure(:navigation, attempt: attempt + retries) do
          begin
            page.go_to(url)
          rescue Ferrum::TimeoutError
            raise unless page_loaded_enough?(page)
          end
        end
        observation.measure(:stabilization, attempt: attempt + retries) do
          stabilize_page(page, loaded_page_url(page, url))
        end
        if page.current_url == "about:blank" && url != "about:blank"
          raise Ferrum::Error, "Request to #{url} finished on about:blank without a public page"
        end
        successful = true
        [page, attempt + retries]
      rescue Ferrum::PendingConnectionsError, Ferrum::TimeoutError, Ferrum::Error => e
        retire_browser(ferrum) if e.is_a?(Ferrum::DeadBrowserError)
        raise unless retryable_navigation_error?(e)
        raise if retries >= NAVIGATION_MAX_RETRIES

        retries += 1
        cleanup_succeeded = close_page(page, observation: observation, attempt: attempt + retries - 1, browser: ferrum)
        page = nil
        raise e unless cleanup_succeeded

        delay = NAVIGATION_RETRY_WAIT * (2**(retries - 1))
        observation.measure(:retry_wait, attempt: attempt + retries - 1) { sleep delay }
        retry
      ensure
        close_page(page, observation: observation, attempt: attempt + retries, browser: ferrum) unless successful || page.nil?
      end
    end
  end
end
