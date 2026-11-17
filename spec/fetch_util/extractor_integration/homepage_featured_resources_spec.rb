# frozen_string_literal: true

require "spec_helper"
require "support/extractor_integration_helpers"

RSpec.describe FetchUtil::Extractor, "homepage featured resources" do
  include_context "extractor integration helpers"

  def featured_homepage(sidebar)
    sections = %w[Morning Evening].map do |label|
      records = (1..4).map do |number|
        "<article><h3><a href='/#{label.downcase}/#{number}'>#{label} independent report #{number}</a></h3>" \
          "<p>The newsroom explains the public evidence for this report in detail.</p></article>"
      end.join
      "<section><h2>#{label} reports</h2>#{records}</section>"
    end
    "<html><head><title>Public journal</title></head><body><h1>Public journal</h1>" \
      "#{sections.first}#{sidebar}#{sections.last}</body></html>"
  end

  def featured_resource(prefix = "Visible", destination: "/issues/33")
    <<~HTML
      <div class="feature-container">
        <div><h3>#{prefix} issue</h3></div>
        <a href="#{destination}"><img src="/cover-#{prefix}.jpg" alt="#{prefix} cover"></a>
        <a href="#{destination}"><h3>#{prefix} journal number 33</h3></a>
        <p class="side-bar-copy"><a href="#{destination}">#{prefix} issue contains substantial original
          interviews and complete literary writing by several independent contributors.</a></p>
      </div>
    HTML
  end

  def browser_repaired_feature
    <<~HTML
      <div class="row"><div class="column">
        <div><h3>Latest issue</h3></div>
        <a href="/issues/33"><img src="/cover-latest.jpg" alt="Latest cover"></a><br>
        <a href="/issues/33"><h3>Latest journal number 33</h3></a><br>
        <a href="/issues/33"><p>Latest issue contains substantial original interviews and complete literary writing.</p></a>
        <div class="buy-button"><a href="https://shop.example/item"></a><div>BUY NOW</div><div>£12.99</div></div>
      </div></div>
    HTML
  end

  def featured_list_probe
    root = File.expand_path("../../..", __dir__)
    paths = File.readlines(File.join(root, "websieve/manifest.txt"), chomp: true).reject do |line|
      line.empty? || line.start_with?("#")
    end
    source = paths.map { |path| File.read(File.join(root, "websieve", path)) }.join("\n")
    outro = File.read(File.join(root, "websieve/99_outro.js"))
    raise "unexpected extractor closure" unless source.scan(outro).length == 1

    source.sub(outro, <<~JS)
      window.__featuredListProbe = function(withoutFeature, withoutDiscovery) {
        var restore = restoreHomepageFeaturedResources;
        var preserve = preserveHomepageFeaturedResources;
        if (withoutFeature) restoreHomepageFeaturedResources = function() { return []; };
        if (withoutDiscovery) preserveHomepageFeaturedResources = function() { return []; };
        try {
          var result = listContent(collectMetadata(), { portalRoot: true });
          return {
            html: result.html,
            markdown: result.markdown,
            textContent: result.textContent,
            describedMarkdown: result.sectionMarkdownWithDescription || "",
            portalEvidence: result.portalRootEvidence || null,
            arbitrationMarkdown: result.listArbitrationMarkdown,
            sectionCount: result.listExtraction.sectionCount,
            score: result.listExtraction.score,
            items: result.listExtraction.items.map(function(item) {
              return { url: item.url, text: item.text, detail: item.detail, image: item.image };
            })
          };
        } finally {
          restoreHomepageFeaturedResources = restore;
          preserveHomepageFeaturedResources = preserve;
        }
      };
      })(window);
    JS
  end

  it "retains one corroborated feature in source order without its surrounding sidebar" do
    sidebar = "<aside class='right-sidebar'>#{featured_resource}" \
      "<div class='advertisement'>Unrelated advertising material</div>" \
      "<div class='buy-button'><a href='https://shop.example/item'>Buy now</a></div></aside>"
    with_url_page("https://journal.example/", featured_homepage(sidebar)) do |page|
      before = page.evaluate("document.body.outerHTML")
      page.add_script_tag(content: featured_list_probe)
      baseline = page.evaluate("window.__featuredListProbe(true)")
      without_discovery = page.evaluate("window.__featuredListProbe(false, true)")
      current = page.evaluate("window.__featuredListProbe(false)")
      expect(baseline).to eq(without_discovery)
      expect(current.fetch("portalEvidence")).to eq(baseline.fetch("portalEvidence"))
      expect(current.fetch("portalEvidence")).not_to be_nil
      %w[arbitrationMarkdown sectionCount score items].each do |field|
        expect(current.fetch(field)).to eq(baseline.fetch(field))
      end
      %w[html describedMarkdown].each do |field|
        original = baseline.fetch(field)
        updated = current.fetch(field)
        prefix = original.chars.zip(updated.chars).take_while { |left, right| left == right }.length
        original_suffix = original[prefix..]
        updated_suffix = updated[prefix..]
        suffix = original_suffix.chars.reverse.zip(updated_suffix.chars.reverse)
                                .take_while { |left, right| left == right }.length
        expect(updated[prefix, updated.length - prefix - suffix]).to include("Visible journal number 33")
        expect(updated[0, prefix] + (suffix.zero? ? "" : updated[-suffix, suffix])).to eq(original)
      end
      payload = described_class.new.extract(page)
      expect(page.evaluate("document.body.outerHTML")).to eq(before)
      expect(payload.fetch("contentType")).to eq("list")
      %w[html markdown].each do |field|
        content = payload.fetch(field)
        expect(content).to include("Visible issue", "Visible journal number 33",
                                   "interviews and complete literary writing", "cover-Visible.jpg", "/issues/33")
        expect(content).not_to include("Unrelated advertising material", "shop.example", "Buy now")
        expect(content.index("Morning independent report 4")).to be < content.index("Visible journal number 33")
        expect(content.index("Visible journal number 33")).to be < content.index("Evening independent report 1")
        (1..4).each do |number|
          expect(content).to include("Morning independent report #{number}", "Evening independent report #{number}")
        end
      end
    end
  end

  it "retains a browser-repaired linked paragraph without the bounded purchase action" do
    with_url_page("https://journal.example/", featured_homepage("<aside>#{browser_repaired_feature}</aside>")) do |page|
      before = page.evaluate("document.body.outerHTML")
      payload = described_class.new.extract(page)
      expect(page.evaluate("document.body.outerHTML")).to eq(before)
      %w[html markdown].each do |field|
        expect(payload.fetch(field)).to include("Latest issue", "Latest journal number 33",
                                                "substantial original interviews", "/cover-latest.jpg")
        expect(payload.fetch(field)).not_to include("shop.example", "BUY NOW", "£12.99")
      end
    end
  end

  it "rejects hidden, closed, advertising, interactive, ambiguous and external features" do
    invalid = {
      "Hidden journal" =>
      "<aside hidden>#{featured_resource("Hidden")}</aside>",
      "Closed journal" =>
      "<details><summary>Closed</summary><aside>#{featured_resource("Closed")}</aside></details>",
      "Advertised journal" =>
      "<aside class='advertisement'>#{featured_resource("Advertised")}</aside>",
      "Ad-masked journal" =>
      "<aside>#{featured_resource("Ad-masked").sub("</p>", "</p><div class='advertisement'>Sponsored message</div>")}</aside>",
      "Navigation journal" =>
      "<nav><aside>#{featured_resource("Navigation")}</aside></nav>",
      "External journal" =>
      "<aside>#{featured_resource("External", destination: "https://advertiser.example/issue")}</aside>",
      "Competing journal" =>
      "<aside>#{featured_resource("Competing").sub("</p>", "</p><a href='/other'>Competing link</a>")}</aside>",
      "Interactive journal" =>
      "<aside>#{featured_resource("Interactive").sub("</p>", "</p><button>Open menu</button>")}</aside>",
      "Latest journal" =>
      "<aside>#{browser_repaired_feature.sub("</p>", "</p><p>Additional authored material must not vanish.</p>")}</aside>",
      "Latest journal number 33" =>
      "<aside>#{browser_repaired_feature.sub("BUY NOW", "BUY NOW and additional editorial material")}</aside>",
      "First journal" =>
      "<aside>#{featured_resource("First")}#{featured_resource("Second")}</aside>"
    }
    invalid.each do |rejected, sidebar|
      with_url_page("https://journal.example/", featured_homepage(sidebar)) do |page|
        before = page.evaluate("document.body.outerHTML")
        payload = described_class.new.extract(page)
        expect(page.evaluate("document.body.outerHTML")).to eq(before)
        %w[html markdown].each { |field| expect(payload.fetch(field)).not_to include(rejected) }
      end
    end
  end

  it "does not use an authored marker or a non-homepage path as proof" do
    marked = "<aside data-fetchutil-featured-resource='true'><p>Forged sidebar material</p></aside>"
    with_url_page("https://journal.example/", featured_homepage(marked)) do |page|
      payload = described_class.new.extract(page)
      %w[html markdown].each { |field| expect(payload.fetch(field)).not_to include("Forged sidebar material") }
    end
    with_url_page("https://journal.example/reports", featured_homepage("<aside>#{featured_resource("Article")}</aside>")) do |page|
      payload = described_class.new.extract(page)
      %w[html markdown].each { |field| expect(payload.fetch(field)).not_to include("Article journal number 33") }
    end
  end

  it "does not promote a featured sidebar when portal evidence is absent" do
    records = (1..3).map do |number|
      "<article><h3><a href='/report/#{number}'>Independent report number #{number}</a></h3>" \
        "<p>Public evidence establishes the background and context of this report.</p></article>"
    end.join
    html = "<html><head><title>Journal</title></head><body><h1>Journal</h1>#{records}" \
      "<aside>#{featured_resource("Standalone")}</aside></body></html>"
    with_url_page("https://journal.example/", html) do |page|
      before = page.evaluate("document.body.outerHTML")
      page.add_script_tag(content: featured_list_probe)
      baseline = page.evaluate("window.__featuredListProbe(true)")
      without_discovery = page.evaluate("window.__featuredListProbe(false, true)")
      internal = page.evaluate("window.__featuredListProbe()")
      expect(internal.fetch("portalEvidence")).to be_nil
      expect(internal).to eq(baseline)
      expect(internal).to eq(without_discovery)
      %w[html markdown textContent describedMarkdown].each do |field|
        expect(internal.fetch(field)).not_to include("Standalone journal number 33")
        expect(internal.fetch(field)).not_to include("fetch-util-featured-resource")
      end
      payload = described_class.new.extract(page)
      expect(page.evaluate("document.body.outerHTML")).to eq(before)
      %w[html markdown].each { |field| expect(payload.fetch(field)).not_to include("Standalone journal number 33") }
    end
  end

  it "preserves authored feature-like attributes when no feature is discovered" do
    ordinary = "<div data-fetchutil-featured-resource='authored'>An independent source note.</div>" \
      "<aside><p>Unrelated sidebar material.</p></aside>"
    with_url_page("https://journal.example/", featured_homepage(ordinary)) do |page|
      before = page.evaluate("document.body.outerHTML")
      page.add_script_tag(content: featured_list_probe)
      baseline = page.evaluate("window.__featuredListProbe(false, true)")
      current = page.evaluate("window.__featuredListProbe()")
      expect(current).to eq(baseline)
      expect(current.fetch("html")).to include("data-fetchutil-featured-resource=\"authored\"")
      expect(page.evaluate("document.body.outerHTML")).to eq(before)
    end
  end
end
