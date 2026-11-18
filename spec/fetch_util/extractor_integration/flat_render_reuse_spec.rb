# frozen_string_literal: true

RSpec.describe "Flat list rendered coverage" do
  include_context "extractor integration helpers"

  def flat_render_probe_source
    root = File.expand_path("../../..", __dir__)
    paths = File.readlines(File.join(root, "websieve/manifest.txt"), chomp: true)
                .reject { |line| line.empty? || line.start_with?("#") }
    source = paths.map { |path| File.read(File.join(root, "websieve", path)) }.join("\n")
    source.sub("})(window);", <<~'JS')
      global.flatRenderProbe = function(mode) {
        return withComposedDomRead(function() {
          var originals = {
            sectioned: sectionedListExtraction,
            flat: sameRootFlatSectionCoverage,
            supplemental: supplementalSameRootSectionCoverage,
            fallback: sameRootFlatListMarkdown,
            descriptions: listDescriptionParts
          };
          var calls = 0;
          var table = document.createElement("table");
          table.innerHTML = "<tr><td><a href='/table'>Tabular source</a></td></tr>";
          var row = table.querySelector("tr");
          var link = row.querySelector("a");
          var tableItem = {text: "Tabular source", url: link.href, detail: "declared detail",
            card: row, sourceNode: link, tableCells: Array.from(row.cells)};
          sectionedListExtraction = function(root) {
            return mode === "none" ? null : {regions: [{node: root, label: "", cards: []}], items: [], score: 0};
          };
          sameRootFlatSectionCoverage = function() { return null; };
          sameRootFlatListMarkdown = function() {
            calls++;
            return originals.fallback.apply(this, arguments);
          };
          listDescriptionParts = function() {
            return mode === "empty" ? [] : originals.descriptions.apply(this, arguments);
          };
          supplementalSameRootSectionCoverage = function(sectioned, items) {
            if (mode === "none") return null;
            if (mode === "table" || mode === "table-premarked") items = [tableItem];
            if (mode === "table-premarked") tableItem.tableReferenceDetail = "existing memo";
            var root = document.querySelector("main");
            return {
              items: items, headings: {},
              renderedSections: {regions: [{node: root, label: "", cards: items}]},
              renderedDescriptions: [],
              markdown: ["present", "table", "table-premarked"].includes(mode) ? "complete prepared rendering" : ""
            };
          };
          try {
            var before = document.body.outerHTML;
            var result = buildListExtraction(document.querySelector("main"), [document.title], {});
            var item = result.items[0];
            var snapshot = {
              calls: calls, markdown: result.markdown,
              urls: result.items.map(function(record) { return record.url; }),
              hasTableMemo: Object.prototype.hasOwnProperty.call(item || {}, "tableReferenceDetail"),
              tableMemo: item && item.tableReferenceDetail,
              unchanged: before === document.body.outerHTML
            };
            snapshot.downstream = listMarkdown(result.items);
            return snapshot;
          } finally {
            sectionedListExtraction = originals.sectioned;
            sameRootFlatSectionCoverage = originals.flat;
            supplementalSameRootSectionCoverage = originals.supplemental;
            sameRootFlatListMarkdown = originals.fallback;
            listDescriptionParts = originals.descriptions;
          }
        })({});
      };
      })(window);
    JS
  end

  def with_flat_render_probe
    cards = %w[one two three].map do |name|
      "<article><h3><a href='/#{name}'>Independent #{name} record</a></h3>" \
        "<p>Complete #{name} description remains available.</p></article>"
    end.join
    html = "<title>Published records</title><main><h1>Published records</h1>#{cards}</main>"
    with_url_page("https://publisher.example.test/", html) do |page|
      page.add_script_tag(path: File.expand_path("../../../lib/fetch_util/assets/vendor/turndown.js", __dir__))
      page.add_script_tag(content: flat_render_probe_source)
      yield page
    end
  end

  it "reuses the already rendered flat coverage without rendering its items again" do
    with_flat_render_probe do |page|
      result = page.evaluate("flatRenderProbe('present')")
      expect(result.fetch("markdown")).to eq("complete prepared rendering")
      expect(result.fetch("urls")).to eq(%w[one two three].map { |name| "https://publisher.example.test/#{name}" })
      expect(result.fetch("downstream")).to include("Independent one record", "Independent three record")
      expect(result.fetch("unchanged")).to be(true)
      expect(result.fetch("calls")).to eq(0)
    end
  end

  it "keeps the empty and non-flat fallback renderers" do
    with_flat_render_probe do |page|
      empty = page.evaluate("flatRenderProbe('empty')")
      ordinary = page.evaluate("flatRenderProbe('none')")
      expect(empty.fetch("calls")).to eq(1)
      expect(empty.fetch("markdown")).to include("Independent one record", "Independent three record")
      expect(ordinary.fetch("calls")).to eq(0)
      expect(ordinary.fetch("markdown")).to include("Independent one record", "Independent three record")
      expect([empty.fetch("unchanged"), ordinary.fetch("unchanged")]).to eq([true, true])
    end
  end

  it "preserves table reference memoization and avoids a redundant pre-memoized render" do
    with_flat_render_probe do |page|
      pending = page.evaluate("flatRenderProbe('table')")
      memoized = page.evaluate("flatRenderProbe('table-premarked')")
      expect(pending).to include("calls" => 1, "hasTableMemo" => true, "tableMemo" => "")
      expect(memoized).to include("calls" => 0, "hasTableMemo" => true, "tableMemo" => "existing memo")
      expect(pending.fetch("markdown")).to eq("complete prepared rendering")
      expect(memoized.fetch("markdown")).to eq("complete prepared rendering")
      expect([pending.fetch("unchanged"), memoized.fetch("unchanged")]).to eq([true, true])
    end
  end
end
