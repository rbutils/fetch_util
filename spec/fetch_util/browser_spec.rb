# frozen_string_literal: true

require 'spec_helper'

RSpec.describe FetchUtil::Browser do
  include_context 'browser spec helpers'

  it 'preserves site origQuery declarations and browser permission queries' do
    routes = %w[const let var function].to_h do |kind|
      declaration = kind == 'function' ? "function origQuery() { return 'site'; }" : "#{kind} origQuery = 'site';"
      value = kind == 'function' ? 'origQuery()' : 'origQuery'
      ["/#{kind}", <<~HTML]
        <!doctype html><html><head><title>not executed</title>
        <script>window.siteErrors = []; window.addEventListener("error", e => window.siteErrors.push(e.message));</script>
        </head><body><main>Local browser compatibility fixture with visible content.</main>
        <script>
          #{declaration}
          document.title = "site script ran";
          document.body.dataset.marker = #{value};
        </script></body></html>
      HTML
    end
    server = LocalAcquisitionServer.new(routes: routes)
    browser = described_class.new(wait: 0, wait_for_idle: false)
    begin
      routes.each_key do |path|
        browser.with_page(server.url(path)) do |page|
          state = page.evaluate(<<~JS)
            ({
              title: document.title, marker: document.body.dataset.marker || null,
              origQueryType: typeof origQuery, webdriver: navigator.webdriver ?? null,
              errors: window.siteErrors
            })
          JS
          expect(state).to eq(
            'title' => 'site script ran', 'marker' => 'site',
            'origQueryType' => path == '/function' ? 'function' : 'string',
            'webdriver' => nil, 'errors' => []
          ), "#{path}: #{state.inspect}"
          permissions = page.evaluate(<<~JS)
            async function() {
              const geo = await navigator.permissions.query({name: 'geolocation'});
              const notifications = await navigator.permissions.query({name: 'notifications'});
              return {geo: geo.state, notifications: notifications.state, expected: Notification.permission};
            }
          JS
          warn "origQuery evidence #{path}: #{state.inspect}; permissions: #{permissions.inspect}"
          expect(%w[granted denied prompt]).to include(permissions['geo']), "#{path}: #{permissions.inspect}"
          expect(permissions['notifications']).to eq(permissions['expected']), "#{path}: #{permissions.inspect}"
        end
      end
    ensure
      browser.quit
      server.close
    end
  end

  it 'raises when no browser executable is available' do
    browser = described_class.new(browser_path: nil)
    browser.instance_variable_set(:@browser_path, nil)

    expect { browser.with_page('https://example.com') {} }.to raise_error(FetchUtil::BrowserError)
  end

  it 'requires a finite positive timeout' do
    [nil, '', 'invalid', 0, -1, Float::INFINITY, Float::NAN].each do |timeout|
      expect do
        described_class.new(timeout: timeout)
      end.to raise_error(ArgumentError, 'timeout must be positive')
    end
  end

  it 'preserves fractional timeout budgets' do
    browser = described_class.new(timeout: 0.25)

    expect(browser.instance_variable_get(:@timeout)).to eq(0.25)
  end

  it 'requires finite nonnegative wait durations' do
    %i[wait idle_duration].each do |name|
      [nil, '', 'invalid', -1, Float::INFINITY, Float::NAN].each do |duration|
        expect do
          described_class.new(name => duration)
        end.to raise_error(ArgumentError, "#{name} must be nonnegative")
      end
    end
  end

  it 'preserves zero and fractional wait durations' do
    browser = described_class.new(wait: 0, idle_duration: 0.125)

    expect(browser.instance_variable_get(:@wait)).to eq(0.0)
    expect(browser.instance_variable_get(:@idle_duration)).to eq(0.125)
  end

  it 'patches empty userAgentData values to a consistent browser profile' do
    browser = browser_without_idle
    script = browser.send(:navigator_patch)

    expect(script).to include('uaData.brands.length === 0')
    expect(script).to include('missingUserAgentData')
    expect(script).to include('platform: "Linux"')
    expect(script).to include('Google Chrome')
  end

  it 'records shadow roots before page scripts can close them' do
    script = browser_without_idle.send(:navigator_patch)

    expect(script).to include(
      FetchUtil::Browser::SHADOW_ROOT_READER_PROPERTY,
      'Object.getOwnPropertyDescriptor(Element.prototype, "attachShadow")',
      'candidateToken !== shadowRootToken',
      'readShadowRoot(shadowRootToken, "set", thisArg, root)'
    )
    expect(script).not_to include('window[shadowRootsKey]')
  end

  it 'owns one immutable browser identity for headers and navigator data' do
    user_agent = +'Mozilla/5.0 Chrome/123.4.5.6'
    accept_language = +'en-US,en;q=0.9'
    browser = described_class.new(user_agent: user_agent, accept_language: accept_language)

    user_agent.replace('changed')
    accept_language.replace('changed')

    headers = browser.instance_variable_get(:@default_headers)
    expect(headers).to include(
      'User-Agent' => 'Mozilla/5.0 Chrome/123.4.5.6',
      'Accept-Language' => 'en-US,en;q=0.9'
    )
    expect(headers.values_at('User-Agent', 'Accept-Language')).to all(be_frozen)
    expect(browser.send(:navigator_patch)).to include('123.4.5.6', '["en-US","en"]')
  end

  it 'owns the browser path used for lazy startup' do
    browser_path = +'/usr/bin/chromium'
    browser = described_class.new(browser_path: browser_path)
    ferrum = instance_double(Ferrum::Browser, evaluate_on_new_document: nil, quit: nil)

    browser_path.replace('/mutated/headless_shell')

    expect(Ferrum::Browser).to receive(:new).with(
      hash_including(
        browser_path: '/usr/bin/chromium',
        browser_options: hash_including('headless' => 'new', 'enable-automation' => false)
      )
    ).and_return(ferrum)

    browser.send(:ensure_browser)

    expect(browser.instance_variable_get(:@browser_path)).to eq('/usr/bin/chromium')
    expect(browser.instance_variable_get(:@browser_path)).to be_frozen
    expect(browser_path).not_to be_frozen
  ensure
    browser&.quit
  end

  it 'owns immutable browser options used for lazy startup' do
    key = +'proxy-server'
    value = +'http://proxy.example:8080'
    options = { key => value, 'nested' => [+'one', { +'two' => +'three' }] }
    browser = described_class.new(browser_path: '/usr/bin/chromium', browser_options: options)
    ferrum = instance_double(Ferrum::Browser, evaluate_on_new_document: nil, quit: nil)

    key.replace('changed-key')
    value.replace('changed-value')
    options.clear

    expect(Ferrum::Browser).to receive(:new).with(
      hash_including(
        browser_options: hash_including(
          'proxy-server' => 'http://proxy.example:8080',
          'nested' => ['one', { 'two' => 'three' }]
        )
      )
    ).and_return(ferrum)

    browser.send(:ensure_browser)

    owned_options = browser.instance_variable_get(:@browser_options)
    expect(owned_options).to be_frozen
    expect(owned_options['proxy-server']).to be_frozen
    expect(owned_options['nested']).to be_frozen
    expect(owned_options['nested'].first).to be_frozen
    expect(owned_options['nested'].last).to be_frozen
    expect(owned_options['nested'].last.keys + owned_options['nested'].last.values).to all(be_frozen)
    expect(options).not_to be_frozen
  ensure
    browser&.quit
  end

  it 'forwards the size policy and preserves explicit JavaScript flags in Ferrum argv' do
    cases = [
      [{}, ['--js-flags=--optimize-for-size']],
      [{ 'js-flags' => '--caller' }, ['--js-flags=--caller']],
      [{ 'js-flags': '--symbol' }, ['--js-flags=--symbol']],
      [{ 'js-flags' => nil }, ['--js-flags']],
      [{ 'js-flags' => false }, ['--js-flags=false']],
      [{ 'js-flags' => '' }, ['--js-flags=']],
      [{ 'js-flags' => '--one', :'js-flags' => '--two' }, ['--js-flags=--one', '--js-flags=--two']]
    ]

    cases.each do |options, expected|
      browser = described_class.new(browser_path: '/usr/bin/chromium',
                                    browser_options: options.merge('proxy-server' => 'http://proxy.example:8080'))
      ferrum = instance_double(Ferrum::Browser, evaluate_on_new_document: nil, quit: nil)
      forwarded = nil
      allow(Ferrum::Browser).to receive(:new) do |**args|
        forwarded = args
        ferrum
      end
      browser.send(:ensure_browser)
      command = Ferrum::Browser::Command.build(Ferrum::Browser::Options.new(forwarded), '/tmp/fetch-util-profile')
      argv = command.to_a
      expect(argv.grep(/\A--js-flags(?:=|\z)/)).to eq(expected)
      expect(argv).to include('--proxy-server=http://proxy.example:8080')
      browser.quit
    end
  end

  it 'owns cyclic browser option containers' do
    nested = {}
    nested['self'] = nested
    options = { 'nested' => nested }

    browser = described_class.new(browser_options: options)
    owned_nested = browser.instance_variable_get(:@browser_options).fetch('nested')

    expect(owned_nested.fetch('self')).to equal(owned_nested)
    expect(owned_nested).to be_frozen
    expect(nested).not_to be_frozen
    expect(options).not_to be_frozen
  end

  it 'normalizes non-ascii urls before navigation' do
    browser = browser_without_idle
    ferrum = instance_double(Ferrum::Browser)
    page = instance_double('FerrumPage')
    normalized_url = 'https://ja.wikipedia.org/wiki/%E6%97%A5%E6%9C%AC'

    stub_ferrum_page_creation(ferrum, page)
    stub_page_navigation(page, current_url: normalized_url)
    allow(browser).to receive(:ensure_browser).and_return(ferrum)
    allow(page).to receive(:close)
    allow(browser).to receive(:stabilize_page)
    allow(browser).to receive(:heavy_script_page?).and_return(false)

    expect(page).to receive(:go_to).with(normalized_url)

    browser.with_page('https://ja.wikipedia.org/wiki/日本') {}
  end

  it 'preserves the one-page block contract for strict lambdas without observation' do
    browser = browser_without_idle
    ferrum = instance_double(Ferrum::Browser)
    page = instance_double('FerrumPage')
    stub_ferrum_page_creation(ferrum, page)
    stub_page_navigation(page)
    allow(browser).to receive(:ensure_browser).and_return(ferrum)
    allow(browser).to receive(:stabilize_page)
    allow(browser).to receive(:heavy_script_page?).and_return(false)
    allow(page).to receive(:close)

    expect(browser.with_page('https://example.com', &->(loaded_page) { loaded_page })).to equal(page)
    expect(page).to have_received(:close).once
  end

  it 'stabilizes and settles against the final redirected url' do
    browser = browser_without_idle
    ferrum = instance_double(Ferrum::Browser)
    page = instance_double('FerrumPage', current_url: 'https://github.com/rbutils/fetch_util/issues/1')

    stub_ferrum_page_creation(ferrum, page)
    allow(browser).to receive(:ensure_browser).and_return(ferrum)
    allow(page).to receive(:evaluate_on_new_document)
    allow(page).to receive(:headers).and_return(double(set: true))
    allow(page).to receive(:bypass_csp)
    allow(page).to receive(:go_to)
    allow(page).to receive(:close)

    expect(browser).to receive(:stabilize_page).with(page, 'https://github.com/rbutils/fetch_util/issues/1')
    expect(browser).to receive(:heavy_script_page?).with(page, 'https://github.com/rbutils/fetch_util/issues/1').and_return(false)

    browser.with_page('https://example.com/redirect') {}
  end

  it 'reuses the browser process across multiple with_page calls' do
    ferrum = instance_double(Ferrum::Browser)
    page1 = instance_double('FerrumPage1')
    page2 = instance_double('FerrumPage2')

    stub_ferrum_page_creation(ferrum, page1, page2)

    [page1, page2].each do |page|
      stub_page_navigation(page)
      stub_page_network(page, instance_double('FerrumNetwork', idle?: true))
      stub_page_evaluate_and_close(page, false)
    end

    browser = browser_with_idle

    results = []
    browser.with_page('https://example.com') { |p| results << p }
    browser.with_page('https://example.org') { |p| results << p }

    expect(results).to eq([page1, page2])
    expect(Ferrum::Browser).to have_received(:new).once
    expect(ferrum).to have_received(:create_page).twice
    expect(page1).to have_received(:evaluate_on_new_document).with(browser.send(:navigator_patch)).once
    expect(page2).to have_received(:evaluate_on_new_document).with(browser.send(:navigator_patch)).once
    expect(page1).to have_received(:close).once
    expect(page2).to have_received(:close).once
  end

  it 'uses browser-level registration when the page has no registration API' do
    ferrum = instance_double(Ferrum::Browser)
    page = instance_double('LegacyFerrumPage')
    stub_ferrum_page_creation(ferrum, page)
    stub_page_navigation(page)
    stub_page_network(page, instance_double('FerrumNetwork', idle?: true))
    stub_page_evaluate_and_close(page, false)
    allow(page).to receive(:respond_to?).with(:evaluate_on_new_document).and_return(false)
    browser = browser_with_idle

    expect { browser.with_page('https://example.com') {} }.not_to raise_error
    expect(ferrum).to have_received(:evaluate_on_new_document).with(browser.send(:navigator_patch)).once
    expect(page).not_to have_received(:evaluate_on_new_document)
  end

  it 'discards a browser whose navigator setup fails' do
    failed_ferrum = instance_double(Ferrum::Browser)
    fresh_ferrum = instance_double(Ferrum::Browser)
    fresh_page = instance_double('FreshFerrumPage')

    allow(Ferrum::Browser).to receive(:new).and_return(failed_ferrum, fresh_ferrum)
    allow(failed_ferrum).to receive(:evaluate_on_new_document)
      .and_raise(Ferrum::Error, 'navigator setup failed')
    allow(failed_ferrum).to receive(:quit)
    allow(fresh_ferrum).to receive(:evaluate_on_new_document)
    allow(fresh_ferrum).to receive(:create_page).and_return(fresh_page)
    stub_page_navigation(fresh_page)
    stub_page_network(fresh_page, instance_double('FerrumNetwork', idle?: true))
    stub_page_evaluate_and_close(fresh_page, false)

    browser = browser_with_idle

    expect do
      browser.with_page('https://example.com') {}
    end.to raise_error(FetchUtil::BrowserError, 'navigator setup failed')

    expect(browser.with_page('https://example.org') { |page| page }).to equal(fresh_page)
    expect(failed_ferrum).to have_received(:quit).once
    expect(Ferrum::Browser).to have_received(:new).twice
  end

  it 'retains a browser when navigator setup and cleanup both fail' do
    failed_ferrum = instance_double(Ferrum::Browser)

    allow(Ferrum::Browser).to receive(:new).and_return(failed_ferrum)
    allow(failed_ferrum).to receive(:evaluate_on_new_document)
      .and_raise(Ferrum::Error, 'navigator setup failed')
    allow(failed_ferrum).to receive(:quit).and_raise(Ferrum::Error, 'shutdown failed')

    browser = browser_with_idle

    expect do
      browser.with_page('https://example.com') {}
    end.to raise_error(FetchUtil::BrowserError, 'navigator setup failed')
    expect do
      browser.with_page('https://example.org') {}
    end.to raise_error(FetchUtil::BrowserError, 'shutdown failed')

    expect(failed_ferrum).to have_received(:quit).twice
    expect(Ferrum::Browser).to have_received(:new).once
  end

  it 'preserves a successful result when page cleanup fails' do
    browser = browser_without_idle
    page = instance_double('FerrumPage')
    ferrum = instance_double(Ferrum::Browser, quit: nil)

    browser.instance_variable_set(:@ferrum, ferrum)
    allow(browser).to receive(:ensure_browser).and_return(ferrum)
    allow(browser).to receive(:load_page_with_retry).and_return(page)
    allow(page).to receive(:current_url).and_return('https://example.com')
    allow(browser).to receive(:heavy_script_page?).and_return(false)
    allow(page).to receive(:close).and_raise(IOError, 'close failed')

    expect(browser.with_page('https://example.com') { :result }).to eq(:result)
    expect(ferrum).to have_received(:quit).once
  end

  it 'preserves a block error when page cleanup also fails' do
    browser = browser_without_idle
    page = instance_double('FerrumPage')
    ferrum = instance_double(Ferrum::Browser, quit: nil)

    browser.instance_variable_set(:@ferrum, ferrum)
    allow(browser).to receive(:ensure_browser).and_return(ferrum)
    allow(browser).to receive(:load_page_with_retry).and_return(page)
    allow(page).to receive(:current_url).and_return('https://example.com')
    allow(browser).to receive(:heavy_script_page?).and_return(false)
    allow(page).to receive(:close).and_raise(IOError, 'close failed')

    expect do
      browser.with_page('https://example.com') { raise 'block failed' }
    end.to raise_error(RuntimeError, 'block failed')
    expect(ferrum).to have_received(:quit).once
  end

  it 'closes a partially acquired page after non-Ferrum navigation setup failure' do
    ferrum = instance_double(Ferrum::Browser)
    page = instance_double('FerrumPage')
    stub_ferrum_page_creation(ferrum, page)
    browser = browser_without_idle
    allow(browser).to receive(:ensure_browser).and_return(ferrum)
    allow(page).to receive(:evaluate_on_new_document)
    allow(page).to receive(:headers).and_return(double(set: nil))
    allow(page).to receive(:bypass_csp).and_raise(IOError, 'header setup failed')
    allow(page).to receive(:close)

    expect { browser.with_page('https://example.com') {} }.to raise_error(IOError, 'header setup failed')
    expect(page).to have_received(:close).once
  end

  it 'retires a dead browser and opens a fresh one for the next URL' do
    dead = instance_double(Ferrum::Browser)
    fresh = instance_double(Ferrum::Browser)
    page = instance_double('DeadFerrumPage')
    fresh_page = instance_double('FreshFerrumPage')
    allow(Ferrum::Browser).to receive(:new).and_return(dead, fresh)
    allow(dead).to receive(:evaluate_on_new_document)
    allow(dead).to receive(:create_page).and_return(page)
    allow(dead).to receive(:quit)
    allow(page).to receive(:evaluate_on_new_document)
    allow(page).to receive(:headers).and_return(double(set: nil))
    allow(page).to receive(:bypass_csp)
    allow(page).to receive(:go_to).and_raise(Ferrum::DeadBrowserError, 'browser disconnected')
    allow(page).to receive(:close)
    allow(fresh).to receive(:evaluate_on_new_document)
    allow(fresh).to receive(:create_page).and_return(fresh_page)
    stub_page_navigation(fresh_page)
    stub_page_network(fresh_page, instance_double('FerrumNetwork', idle?: true))
    stub_page_evaluate_and_close(fresh_page, false)
    browser = browser_with_idle

    expect { browser.with_page('https://example.com') {} }
      .to raise_error(FetchUtil::BrowserError, 'browser disconnected')
    expect(browser.with_page('https://example.org') { |result| result }).to equal(fresh_page)
    expect(dead).to have_received(:quit).once
    expect(Ferrum::Browser).to have_received(:new).twice
  end

  it 'discards a dead browser when page creation fails' do
    dead = instance_double(Ferrum::Browser)
    fresh = instance_double(Ferrum::Browser)
    fresh_page = instance_double('FreshFerrumPage')
    allow(Ferrum::Browser).to receive(:new).and_return(dead, fresh)
    allow(dead).to receive(:evaluate_on_new_document)
    allow(dead).to receive(:create_page).and_raise(Ferrum::DeadBrowserError, 'browser disconnected')
    allow(dead).to receive(:quit)
    allow(fresh).to receive(:evaluate_on_new_document)
    allow(fresh).to receive(:create_page).and_return(fresh_page)
    stub_page_navigation(fresh_page)
    stub_page_network(fresh_page, instance_double('FerrumNetwork', idle?: true))
    stub_page_evaluate_and_close(fresh_page, false)
    browser = browser_with_idle

    expect { browser.with_page('https://example.com') {} }
      .to raise_error(FetchUtil::BrowserError, 'browser disconnected')
    expect(browser.with_page('https://example.org') { |page| page }).to equal(fresh_page)
    expect(dead).to have_received(:quit).once
    expect(Ferrum::Browser).to have_received(:new).twice
  end

  it 'keeps pending shutdown ahead of a fresh browser after ordinary setup and quit errors' do
    failed = instance_double(Ferrum::Browser)
    fresh = instance_double(Ferrum::Browser)
    fresh_page = instance_double('FreshFerrumPage')
    quit_count = 0
    allow(Ferrum::Browser).to receive(:new).and_return(failed, fresh)
    allow(failed).to receive(:evaluate_on_new_document).and_raise(IOError, 'navigator setup failed')
    allow(failed).to receive(:quit) do
      quit_count += 1
      raise IOError, 'shutdown failed' if quit_count == 1
    end
    allow(fresh).to receive(:evaluate_on_new_document)
    allow(fresh).to receive(:create_page).and_return(fresh_page)
    stub_page_navigation(fresh_page)
    stub_page_network(fresh_page, instance_double('FerrumNetwork', idle?: true))
    stub_page_evaluate_and_close(fresh_page, false)
    browser = browser_with_idle

    expect { browser.with_page('https://example.com') {} }.to raise_error(IOError, 'navigator setup failed')
    expect(browser.with_page('https://example.org') { |page| page }).to equal(fresh_page)
    expect(failed).to have_received(:quit).twice
    expect(Ferrum::Browser).to have_received(:new).twice
  end

  it 'cleans up a real tab after extraction failure and reuses Chromium on the next URL' do
    browser_path = ENV['BROWSER_PATH'] || described_class::BROWSER_CANDIDATES.find { |path| File.executable?(path) }
    skip 'Chromium is unavailable' if !browser_path && ENV['FETCH_UTIL_ALLOW_MISSING_CHROMIUM'] == '1'
    browser = described_class.new(browser_path: browser_path, wait: 0, wait_for_idle: false)
    events = []
    observation = FetchUtil.const_get(:PhaseObservation, false).new(
      url: 'data:text/html,<title>test</title>', callback: ->(event) { events << event }
    )

    expect do
      browser.with_page('data:text/html,<title>failed</title>', observation: observation) do
        raise IOError, 'extraction failed'
      end
    end.to raise_error(IOError, 'extraction failed')
    pages_after_failure = browser.instance_variable_get(:@ferrum).pages.length
    expect(browser.with_page('data:text/html,<title>recovered</title>', observation: observation) do |page|
      page.evaluate('document.title')
    end).to eq('recovered')
    expect(browser.instance_variable_get(:@ferrum).pages.length).to eq(pages_after_failure)
    expect(events.map { |event| event[:phase] }.uniq).to include(:browser_launch, :navigation, :stabilization, :cleanup)
  ensure
    browser&.quit
  end

  it 'installs the navigator patch before real page scripts execute' do
    browser_path = ENV['BROWSER_PATH'] || described_class::BROWSER_CANDIDATES.find { |path| File.executable?(path) }
    skip 'Chromium is unavailable' if !browser_path && ENV['FETCH_UTIL_ALLOW_MISSING_CHROMIUM'] == '1'
    browser = described_class.new(browser_path: browser_path, wait: 0, wait_for_idle: false)
    html = '<script>document.title = String(navigator.webdriver)</script>'

    expect(browser.with_page("data:text/html,#{html}") { |page| page.evaluate('document.title') }).to eq('undefined')
  ensure
    browser&.quit
  end

  it 'shuts down the browser process on quit' do
    ferrum = instance_double(Ferrum::Browser)
    page = instance_double('FerrumPage')

    stub_ferrum_page_creation(ferrum, page)
    allow(ferrum).to receive(:quit)
    stub_page_navigation(page)
    stub_page_network(page, instance_double('FerrumNetwork', idle?: true))
    stub_page_evaluate_and_close(page, false)

    browser = browser_with_idle
    browser.with_page('https://example.com') {}
    browser.quit

    expect(ferrum).to have_received(:quit).once
  end

  it 'does not launch a fresh browser while shutdown keeps failing' do
    stale_ferrum = instance_double(Ferrum::Browser)
    stale_page = instance_double('StaleFerrumPage')

    allow(Ferrum::Browser).to receive(:new).and_return(stale_ferrum)
    allow(stale_ferrum).to receive(:evaluate_on_new_document)
    allow(stale_ferrum).to receive(:create_page).and_return(stale_page)
    allow(stale_ferrum).to receive(:quit).and_raise(Ferrum::Error, 'shutdown failed')
    stub_page_navigation(stale_page)
    stub_page_network(stale_page, instance_double('FerrumNetwork', idle?: true))
    stub_page_evaluate_and_close(stale_page, false)

    browser = browser_with_idle
    browser.with_page('https://example.com') {}

    expect { browser.quit }.to raise_error(Ferrum::Error, 'shutdown failed')
    expect { browser.with_page('https://example.org') {} }.to raise_error(FetchUtil::BrowserError, 'shutdown failed')
    expect(stale_ferrum).to have_received(:quit).twice
    expect(Ferrum::Browser).to have_received(:new).once
  end

  it 'retains a pending browser after repeated shutdown failures' do
    stale_ferrum = instance_double(Ferrum::Browser)
    fresh_ferrum = instance_double(Ferrum::Browser)
    stale_page = instance_double('StaleFerrumPage')
    fresh_page = instance_double('FreshFerrumPage')
    quit_count = 0
    allow(Ferrum::Browser).to receive(:new).and_return(stale_ferrum, fresh_ferrum)
    allow(stale_ferrum).to receive(:evaluate_on_new_document)
    allow(stale_ferrum).to receive(:create_page).and_return(stale_page)
    allow(stale_ferrum).to receive(:quit) do
      quit_count += 1
      raise Ferrum::Error, 'shutdown failed' if quit_count < 3
    end
    allow(fresh_ferrum).to receive(:evaluate_on_new_document)
    allow(fresh_ferrum).to receive(:create_page).and_return(fresh_page)
    [stale_page, fresh_page].each do |page|
      stub_page_navigation(page)
      stub_page_network(page, instance_double('FerrumNetwork', idle?: true))
      stub_page_evaluate_and_close(page, false)
    end
    browser = browser_with_idle
    browser.with_page('https://example.com') {}

    expect { browser.quit }.to raise_error(Ferrum::Error, 'shutdown failed')
    expect { browser.with_page('https://example.org') {} }
      .to raise_error(FetchUtil::BrowserError, 'shutdown failed')
    expect(browser.with_page('https://example.net') { |page| page }).to equal(fresh_page)
    expect(quit_count).to eq(3)
    expect(Ferrum::Browser).to have_received(:new).twice
  end

  it 'finishes a pending shutdown before launching a fresh browser' do
    stale_ferrum = instance_double(Ferrum::Browser)
    fresh_ferrum = instance_double(Ferrum::Browser)
    stale_page = instance_double('StaleFerrumPage')
    fresh_page = instance_double('FreshFerrumPage')
    browsers = [stale_ferrum, fresh_ferrum]
    events = []
    shutdown_attempts = 0

    allow(Ferrum::Browser).to receive(:new) do
      events << :launch
      browsers.shift
    end
    allow(stale_ferrum).to receive(:evaluate_on_new_document)
    allow(fresh_ferrum).to receive(:evaluate_on_new_document)
    allow(stale_ferrum).to receive(:create_page).and_return(stale_page)
    allow(fresh_ferrum).to receive(:create_page).and_return(fresh_page)
    allow(stale_ferrum).to receive(:quit) do
      events << :shutdown
      shutdown_attempts += 1
      raise Ferrum::Error, 'shutdown failed' if shutdown_attempts == 1
    end

    [stale_page, fresh_page].each do |page|
      stub_page_navigation(page)
      stub_page_network(page, instance_double('FerrumNetwork', idle?: true))
      stub_page_evaluate_and_close(page, false)
    end

    browser = browser_with_idle
    browser.with_page('https://example.com') {}

    expect { browser.quit }.to raise_error(Ferrum::Error, 'shutdown failed')
    expect(browser.with_page('https://example.org') { |page| page }).to equal(fresh_page)
    expect(events).to eq(%i[launch shutdown shutdown launch])
    expect(Ferrum::Browser).to have_received(:new).twice
  end

  it 'is safe to call quit without any prior with_page calls' do
    browser = browser_without_idle
    expect { browser.quit }.not_to raise_error
  end
end
