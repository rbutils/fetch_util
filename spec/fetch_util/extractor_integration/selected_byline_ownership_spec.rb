# frozen_string_literal: true

require "spec_helper"
require "support/extractor_integration_helpers"

RSpec.describe "Selected list byline ownership" do
  include_context "extractor integration helpers"

  def selected_byline_probe
    root = File.expand_path("../../..", __dir__)
    paths = File.readlines(File.join(root, "websieve/manifest.txt"), chomp: true)
                .reject { |line| line.empty? || line.start_with?("#") }
    source = paths.map { |path| File.read(File.join(root, "websieve", path)) }.join("\n")
    outro = File.read(File.join(root, "websieve/99_outro.js"))
    raise "unexpected extractor closure" unless source.scan(outro).length == 1

    source.sub(outro, <<~JS)
      window.__selectedBylineProbe = function(root, items, mode) {
        if (mode === "different-card") items[1].card = items[1].sourceNode;
        if (mode === "source-ordered") items[1].sourceOrderedHeadingCard = true;
        if (mode === "different-author") items[0].author = "An unrelated field";
        if (mode === "distinct-label") items[1].displayText = "Alice, editor at large";
        if (mode === "represented-summary") items[1].summary = listTextWithReferences(items[1].sourceNode.parentElement);
        if (mode === "independent-summary") items[1].summary = "An independently authored summary";
        mergeDuplicateRecordAuthorContext(root, items);
        return items.map(function(item) { return { id: item.sourceNode.id, author: item.author || "" }; });
      };
      window.__selectedBylineSectionProbe = function(root, regions) {
        regions.forEach(function(region) {
          region.cards.forEach(function(item) {
            if (item.useRepresentedSummary) item.summary = listTextWithReferences(item.sourceNode.parentElement);
          });
        });
        sectionRegions = function() { return regions; };
        return sectionedListExtraction(root);
      };
      window.__selectedBylineUnrepresented = function(root, items) {
        return listUnrepresentedMetadataReferences({root: root, items: items}, []).map(function(part) { return part.markdown; });
      };
      window.__selectedBylineExtract = function() { return fetchUtilExtractApi.extract({reader_mode: false}); };
      })(window);
    JS
  end

  def selected_byline_items(page, mode = nil)
    page.evaluate(<<~JS)
      (function() {
        var root = document.querySelector("main");
        var items = Array.from(root.querySelectorAll("[data-selected]")).map(function(link) {
          var card = link.id === "headline" ? link : link.closest("li, article");
          return { text: link.textContent, url: link.href, card: card, sourceNode: link, author: "" };
        });
        return window.__selectedBylineProbe(root, items, #{mode.to_json});
      })()
    JS
  end

  it "retains one physically represented byline without losing independent author records" do
    html = <<~HTML
      <html><body><main>
        <ul>
          <li><div><a id="headline" data-selected class="relHeadline" href="/story/one">An independently selected report</a>
          <p class="railAuthor">By <a id="byline" data-selected href="/authors/alice">Alice Reporter</a></p></div></li>
          <li><a id="directory" data-selected href="/authors/alice">Alice Reporter</a></li>
        </ul>
      </main></body></html>
    HTML

    with_url_page("https://newsroom.example/", html) do |page|
      page.add_script_tag(content: selected_byline_probe)
      before = page.evaluate("document.body.outerHTML")
      result = selected_byline_items(page)
      expect(result.map { |item| item.fetch("id") }).to eq(%w[headline directory])
      expect(result.first.fetch("author")).to eq("By <a id=\"byline\"></a>[Alice Reporter](https://newsroom.example/authors/alice)")
      %w[different-card source-ordered different-author distinct-label].each do |mode|
        expect(selected_byline_items(page, mode).map { |item| item.fetch("id") }).to eq(%w[headline byline directory])
      end
      expect(page.evaluate("document.body.outerHTML")).to eq(before)
    end
  end

  it "keeps ambiguous and independently nested author selections" do
    html = <<~HTML
      <html><body><main><ul>
        <li><a id="headline" data-selected class="relHeadline" href="/story/one">An independently selected report</a>
        <p class="railAuthor">By <a id="byline" data-selected href="/authors/alice">Alice Reporter</a></p>
        <p class="railAuthor">By <a href="/authors/bob">Bob Reporter</a></p></li>
        <li><article><a id="nested" data-selected href="/authors/carol">Carol Reporter</a></article></li>
      </ul></main></body></html>
    HTML

    with_url_page("https://newsroom.example/", html) do |page|
      page.add_script_tag(content: selected_byline_probe)
      before = page.evaluate("document.body.outerHTML")
      result = selected_byline_items(page)
      expect(result.map { |item| item.fetch("id") }).to eq(%w[headline byline nested])
      expect(result.first.fetch("author")).to eq("")
      expect(page.evaluate("document.body.outerHTML")).to eq(before)
    end
  end

  it "keeps a separately selected rich same-story reference and its byline record" do
    html = <<~HTML
      <html><body><main><ul>
        <li><div><a id="headline" data-selected class="relHeadline" href="/story/one">An independently selected report</a>
        <a id="related" data-selected href="/story/one">A related perspective</a>
        <p class="railAuthor">By <a id="byline" data-selected href="/authors/alice">Alice Reporter</a></p></div></li>
      </ul></main></body></html>
    HTML

    with_url_page("https://newsroom.example/", html) do |page|
      page.add_script_tag(content: selected_byline_probe)
      before = page.evaluate("document.body.outerHTML")
      result = selected_byline_items(page)
      expect(result.map { |item| item.fetch("id") }).to eq(%w[headline related byline])
      expect(page.evaluate("document.body.outerHTML")).to eq(before)
    end
  end

  it "keeps section items and their rendered card collections in sync" do
    html = <<~HTML
      <html><body><main>
        <section id="desk"><h2>City desk</h2><ul>
          <li><a id="headline" class="relHeadline" href="/story/one">An independently selected report</a>
          <p class="railAuthor">By <a id="byline" href="/authors/alice">Alice Reporter</a></p></li>
          <li><a id="directory" href="/authors/alice">Alice Reporter</a></li>
        </ul></section>
        <section id="other-desk"><h2>Other desk</h2><ul>
          <li><a id="other" href="/story/two">Another independently selected report</a></li>
        </ul></section>
      </main></body></html>
    HTML

    with_url_page("https://newsroom.example/", html) do |page|
      page.add_script_tag(content: selected_byline_probe)
      before = page.evaluate("document.body.outerHTML")
      result = page.evaluate(<<~JS)
        (function() {
          var root = document.querySelector("main");
          function item(id, card) {
            var link = document.getElementById(id);
            return { text: link.textContent, url: link.href, card: card || link.closest("li"), sourceNode: link, author: "" };
          }
          var headline = document.getElementById("headline");
          var desk = document.getElementById("desk");
          var otherDesk = document.getElementById("other-desk");
          var regions = [
            { node: desk, headingNode: desk.querySelector("h2"), label: "City desk",
              cards: [item("headline", headline), item("byline"), item("directory")] },
            { node: otherDesk, headingNode: otherDesk.querySelector("h2"), label: "Other desk", cards: [item("other")] }
          ];
          var result = window.__selectedBylineSectionProbe(root, regions);
        return { items: result.items.map(function(entry) { return entry.sourceNode.id; }),
            cards: result.regions.map(function(region) { return region.cards.map(function(entry) { return entry.sourceNode.id; }); }),
            markdown: result.markdown };
        })()
      JS

      expect(result.fetch("items")).to eq(%w[headline directory other])
      expect(result.fetch("cards")).to eq([%w[headline directory], %w[other]])
      expect(result.fetch("markdown").scan("[Alice Reporter](https://newsroom.example/authors/alice)").length).to eq(2)
      expect(result.fetch("markdown")).to include("## City desk", "## Other desk")
      expect(page.evaluate("document.body.outerHTML")).to eq(before)
    end
  end

  it "does not discard independently owned context when suppressing a selected byline" do
    html = <<~HTML
      <html><body><main>
        <section id="desk"><h2>City desk</h2><ul>
          <li><a id="headline" class="relHeadline" href="/story/one">An independently selected report</a>
          <p class="railAuthor">By <a id="byline" href="/authors/alice">Alice Reporter</a></p>
          <time datetime="2026-11-18">November 18, 2026</time>
          <p class="summary">A substantive independently authored summary.</p></li>
          <li><a id="directory" href="/authors/alice">Alice Reporter</a></li>
        </ul></section>
        <section id="other-desk"><h2>Other desk</h2><ul>
          <li><a id="other" href="/story/two">Another independently selected report</a></li>
        </ul></section>
      </main></body></html>
    HTML

    with_url_page("https://newsroom.example/", html) do |page|
      page.add_script_tag(content: selected_byline_probe)
      before = page.evaluate("document.body.outerHTML")
      result = page.evaluate(<<~JS)
        (function() {
          var root = document.querySelector("main");
          function item(id, card) {
            var link = document.getElementById(id);
            return { text: link.textContent, url: link.href, card: card || link.closest("li"), sourceNode: link, author: "" };
          }
          var headline = document.getElementById("headline");
          var desk = document.getElementById("desk");
          var otherDesk = document.getElementById("other-desk");
          var regions = [
            { node: desk, headingNode: desk.querySelector("h2"), label: "City desk",
              cards: [item("headline", headline), item("byline"), item("directory")] },
            { node: otherDesk, headingNode: otherDesk.querySelector("h2"), label: "Other desk", cards: [item("other")] }
          ];
          var result = window.__selectedBylineSectionProbe(root, regions);
          return { markdown: result.markdown };
        })()
      JS

      expect(result.fetch("markdown")).to include("November 18, 2026", "A substantive independently authored summary.")
      expect(result.fetch("markdown")).to include("[Alice Reporter](https://newsroom.example/authors/alice)")
      expect(page.evaluate("document.body.outerHTML")).to eq(before)
    end
  end

  it "keeps unselected physical thumbnail links in source order when their byline is represented" do
    html = <<~HTML
      <html><body><main>
        <section id="desk"><h2>City desk</h2><ul><li>
          <a class="first-thumbnail" href="/story/one" title="First cover"></a>
          <a id="headline" class="relHeadline" href="/story/one">An independently selected report</a>
          <a class="second-thumbnail" href="/story/one" title="Second cover"></a>
          <p class="railAuthor">By <a id="byline" href="/authors/alice">Alice Reporter</a></p>
        </li></ul></section>
        <section id="other-desk"><h2>Other desk</h2><ul>
          <li><a id="other" href="/story/two">Another independently selected report</a></li>
        </ul></section>
      </main></body></html>
    HTML

    with_url_page("https://newsroom.example/", html) do |page|
      page.add_script_tag(content: selected_byline_probe)
      before = page.evaluate("document.body.outerHTML")
      result = page.evaluate(<<~JS)
        (function() {
          var root = document.querySelector("main");
          function item(id, card) {
            var link = document.getElementById(id);
            return { text: link.textContent, url: link.href, card: card || link.closest("li"), sourceNode: link };
          }
          var headline = document.getElementById("headline");
          var byline = item("byline");
          byline.useRepresentedSummary = true;
          var desk = document.getElementById("desk");
          var otherDesk = document.getElementById("other-desk");
          var regions = [
            { node: desk, headingNode: desk.querySelector("h2"), label: "City desk",
              cards: [item("headline", headline), byline] },
            { node: otherDesk, headingNode: otherDesk.querySelector("h2"), label: "Other desk", cards: [item("other")] }
          ];
          var result = window.__selectedBylineSectionProbe(root, regions);
          return { items: result.items.map(function(entry) { return entry.sourceNode.id; }),
            markdown: result.markdown, references: window.__selectedBylineUnrepresented(root, result.items) };
        })()
      JS

      markdown = result.fetch("markdown")
      expect(result.fetch("items")).to eq(%w[headline other])
      expect(markdown.scan("[Alice Reporter](https://newsroom.example/authors/alice)").length).to eq(1)
      first = markdown.index("[First cover](https://newsroom.example/story/one)")
      headline = markdown.index("[An independently selected report](https://newsroom.example/story/one)")
      second = markdown.index("[Second cover](https://newsroom.example/story/one)")
      expect([first, headline, second]).to all(be_a(Integer))
      expect(first).to be < headline
      expect(headline).to be < second
      expect(result.fetch("references")).to eq([])
      expect(page.evaluate("document.body.outerHTML")).to eq(before)
    end
  end

  it "does not suppress a byline with an independent summary or a named thumbnail" do
    html = <<~HTML
      <html><body><main><ul><li>
        <a id="headline" data-selected class="relHeadline" href="/story/one">An independently selected report</a>
        <p class="railAuthor">By <a id="byline" data-selected href="/authors/alice">Alice Reporter</a></p>
      </li></ul></main></body></html>
    HTML

    with_url_page("https://newsroom.example/", html) do |page|
      page.add_script_tag(content: selected_byline_probe)
      expect(selected_byline_items(page, "represented-summary").map { |item| item.fetch("id") }).to eq(%w[headline])
      expect(selected_byline_items(page, "independent-summary").map { |item| item.fetch("id") }).to eq(%w[headline byline])
      page.evaluate(<<~JS)
        (function() {
          var link = document.createElement("a");
          link.href = "/story/one";
          link.id = "cover-target";
          document.querySelector("li").prepend(link);
        })()
      JS
      before = page.evaluate("document.body.outerHTML")
      expect(selected_byline_items(page, "represented-summary").map { |item| item.fetch("id") }).to eq(%w[headline byline])
      expect(page.evaluate("document.body.outerHTML")).to eq(before)
    end
  end

  it "extracts a selected headline and its byline once through the ordinary list path" do
    html = <<~HTML
      <html><head><title>Public journal</title></head><body><main>
        <h1>Public journal</h1>
        <ul class="articleStrip"><li>
          <a class="thumbnail" href="/stories/one" title="A detailed report on the city"></a>
          <div class="relatedBlurb"><a class="relHeadline" href="/stories/one">A detailed report on the city</a>
          <p class="railAuthor">By <a href="/authors/alice">Alice Reporter</a></p></div>
        </li></ul>
        <section><h2>More public reports</h2>
          #{(2..8).map { |number| "<article><h3><a href='/stories/#{number}'>Independent city report number #{number}</a></h3><p>Public evidence and context for this independent report.</p></article>" }.join}
        </section>
      </main></body></html>
    HTML

    with_url_page("https://newsroom.example/", html) do |page|
      inject_standalone_extractor(page)
      page.add_script_tag(content: selected_byline_probe)
      before = page.evaluate("document.body.outerHTML")
      payload = page.evaluate("window.__selectedBylineExtract()")
      markdown = payload.fetch("markdown")
      native = Nokogiri::HTML5.fragment(payload.fetch("html"))

      expect(payload.fetch("contentType")).to eq("list")
      expect(markdown.scan("[Alice Reporter](https://newsroom.example/authors/alice)").length).to eq(1)
      expect(markdown).not_to include("- [Alice Reporter](https://newsroom.example/authors/alice)")
      expect(markdown).to include("[A detailed report on the city](https://newsroom.example/stories/one)")
      expect(native.css('a[href$="/authors/alice"]').map(&:text)).to eq(["Alice Reporter"])
      expect(native.css('a[href$="/stories/one"]').length).to eq(2)
      expect(page.evaluate("document.body.outerHTML")).to eq(before)
    end
  end
end
