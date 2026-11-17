# frozen_string_literal: true

RSpec.describe "FetchUtil homepage information asides" do
  include_context "extractor integration helpers"

  def information_catalog(prefix, count: 6)
    entries = (1..count).map do |number|
      <<~HTML
        <div><img src="/#{prefix}-#{number}.svg" alt="#{prefix} illustration #{number}">
          <h3>#{prefix} category #{number}</h3>
          <p>#{prefix} material #{number}: Alpha • Beta • Gamma</p>
        </div>
      HTML
    end.join
    "<h2>#{prefix} catalog</h2><div>#{entries}</div>"
  end

  def information_metrics(prefix, count: 3)
    entries = (1..count).map do |number|
      <<~HTML
        <div><div><div>#{prefix} measure #{number}</div>
          <div><span id="#{prefix}--greenShare-#{number}">#{number},62</span> <span>MW</span></div></div>
          <div>#{number}.647 participants</div></div>
      HTML
    end.join
    "<div>#{entries}</div><p>#{prefix} complete source note.</p>"
  end

  def information_homepage(extra, reports: 8)
    records = (1..reports).map do |number|
      <<~HTML
        <article><h2><a href="/report-#{number}">Independent publication #{number}</a></h2>
          <p>Authored report #{number} describes the independent public findings in detail.</p></article>
      HTML
    end.join
    <<~HTML
      <html><head><title>Public collection</title></head><body><main>
        <section>#{records}</section>#{extra}
      </main></body></html>
    HTML
  end

  it "retains complete owned catalogs and metrics in order without mutating the source" do
    extra = "<aside>#{information_catalog("Visible", count: 8)}</aside>" \
            "<aside>#{information_metrics("Measured")}</aside>"
    with_url_page("https://publisher.example/", information_homepage(extra)) do |page|
      before = page.evaluate("document.body.innerHTML")
      payload = extract_payload(page, reader_mode: false)
      expect(payload.fetch("contentType")).to eq("list")
      expect(page.evaluate("document.body.innerHTML")).to eq(before)
      %w[html markdown].each do |field|
        text = payload.fetch(field)
        (1..8).each do |number|
          expect(text).to include("Visible category #{number}", "Visible material #{number}", "/Visible-#{number}.svg")
          expect(text.scan("Visible category #{number}").length).to eq(1)
        end
        (1..3).each do |number|
          expect(text).to include("Measured measure #{number}", "#{number},62", "#{number}.647 participants")
          expect(text.scan("Measured measure #{number}").length).to eq(1)
        end
        expect(text).to include("Measured complete source note.")
        expect(text.index("Visible category 8")).to be < text.index("Measured measure 1")
      end
    end
  end

  it "does not retain unrelated, promotional, interactive or hidden collections" do
    extra = [
      "<aside><p>Ordinary unrelated sidebar</p></aside>",
      "<aside class='advertisement'>#{information_catalog("Advertisement")}</aside>",
      "<aside class='sidebar'>#{information_catalog("Sidebar")}</aside>",
      "<aside>#{information_catalog("Linked")}<a href='/promotion'>Promotion</a></aside>",
      "<aside>#{information_metrics("Control")}<button>Open menu</button></aside>",
      "<aside>#{information_catalog("NestedAd")}<div class='advertisement'>Sponsored module</div></aside>",
      "<aside>#{information_catalog("NestedRelated")}<div class='related-posts'>Related module</div></aside>",
      "<aside>#{information_metrics("NestedShare")}<div class='share-widget'><span>123</span></div></aside>",
      "<aside hidden>#{information_catalog("Hidden")}</aside>",
      "<details><summary>Closed collection</summary><aside>#{information_catalog("Closed")}</aside></details>",
      "<section><aside>#{information_catalog("Nested")}</aside></section>"
    ].join
    with_url_page("https://publisher.example/", information_homepage(extra)) do |page|
      before = page.evaluate("document.body.innerHTML")
      payload = extract_payload(page, reader_mode: false)
      expect(page.evaluate("document.body.innerHTML")).to eq(before)
      %w[html markdown].each do |field|
        expect(payload.fetch(field)).not_to include(
          "Ordinary unrelated sidebar", "Advertisement catalog", "Sidebar catalog", "Linked catalog",
          "Control measure", "NestedAd catalog", "NestedRelated catalog", "NestedShare measure",
          "Hidden catalog", "Closed catalog", "Nested catalog"
        )
      end
    end
  end

  it "ignores catalog headings for portal evidence without changing its records" do
    html = information_homepage("", reports: 12)
    with_url_page("https://publisher.example/", html) do |page|
      baseline = extract_payload(page, reader_mode: false)
      markup = "<aside>#{information_catalog("Evidence", count: 8)}</aside>"
      page.evaluate_func("(html) => document.querySelector('main').insertAdjacentHTML('beforeend', html)", markup)
      before = page.evaluate("document.body.innerHTML")
      current = extract_payload(page, reader_mode: false)

      expect(page.evaluate("document.body.innerHTML")).to eq(before)
      expect(current.fetch("contentType")).to eq(baseline.fetch("contentType"))
      expect(current.fetch("portalRootEvidence")).to eq(baseline.fetch("portalRootEvidence"))
      %w[html markdown].each do |field|
        expect(current.fetch(field)).to include("Evidence category 8")
        (1..12).each { |number| expect(current.fetch(field)).to include("Independent publication #{number}") }
      end
    end
  end

  it "does not trust a main element inside a navigation owner or non-homepage path" do
    main = information_homepage("<aside>#{information_catalog("Foreign")}</aside>")
    html = main.sub("<body><main>", "<body><nav><main>").sub("</main></body>", "</main></nav></body>")
    with_url_page("https://publisher.example/", html) do |page|
      payload = extract_payload(page, reader_mode: false)
      %w[html markdown].each { |field| expect(payload.fetch(field)).not_to include("Foreign catalog") }
    end

    with_url_page("https://publisher.example/articles", information_homepage("<aside>#{information_catalog("Article")}</aside>")) do |page|
      payload = extract_payload(page, reader_mode: false)
      %w[html markdown].each { |field| expect(payload.fetch(field)).not_to include("Article catalog") }
    end
  end
end
