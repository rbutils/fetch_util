# frozen_string_literal: true

RSpec.describe "Fallback headline card text" do
  include_context "extractor integration helpers"

  def fallback_card_text_probe_source
    root = File.expand_path("../../..", __dir__)
    paths = File.readlines(File.join(root, "websieve/manifest.txt"), chomp: true)
                .reject { |line| line.empty? || line.start_with?("#") }
    source = paths.map { |path| File.read(File.join(root, "websieve", path)) }.join("\n")
    source.sub("})(window);", <<~'JS')
      global.fallbackCardTextProbe = function(mode) {
        return withComposedDomRead(function() {
          var original = genericListCardText;
          var calls = 0;
          genericListCardText = function() {
            calls++;
            return original.apply(this, arguments);
          };
          try {
            var body = document.body.outerHTML;
            var root = document.createElement("main");
            root.innerHTML = document.querySelector("main").innerHTML;
            var before = root.outerHTML;
            var items = extractListItems(root, {});
            var firstCalls = calls;
            var context = items.__fetchUtilFallbackContext;
            if (mode === "covered") context.coveredRecordTables = [root.querySelector("table")];
            if (mode === "supporting") context.supportingLinks.add(root.querySelector("article a"));
            var fallback = extractFallbackHeadlineItems(root, context, items.__fetchUtilRepeatedRecordByLink);
            var secondCalls = calls - firstCalls;
            var standaloneContext = {supportingLinks: context.supportingLinks,
              coveredRecordTables: context.coveredRecordTables};
            var standalone = extractFallbackHeadlineItems(root, standaloneContext, items.__fetchUtilRepeatedRecordByLink);
            var snapshot = function(records) {
              return records.map(function(item) {
                return {text: item.text, url: item.url, detail: item.detail, summary: item.summary,
                  author: item.author, time: item.time, category: item.category};
              });
            };
            var cached = snapshot(fallback);
            var independent = snapshot(standalone);
            var firstDetail = fallback[0] && fallback[0].detail;
            var unchangedRoot = before === root.outerHTML;
            root.querySelector("article p").textContent = "Changed source description for a later scan.";
            var changed = extractFallbackHeadlineItems(root);
            return {
              firstCalls: firstCalls, secondCalls: secondCalls,
              cached: cached, independent: independent, changed: snapshot(changed),
              firstDetail: firstDetail, unchangedRoot: unchangedRoot,
              unchangedBody: body === document.body.outerHTML
            };
          } finally {
            genericListCardText = original;
          }
        })({});
      };
      })(window);
    JS
  end

  def with_fallback_card_text_probe
    cards = %w[one two three].map do |name|
      "<article><h3><a href='/#{name}'>Independent #{name} record</a></h3>" \
        "<p>Complete #{name} description remains available.</p></article>"
    end.join
    table = "<table><thead><tr><th>Title</th><th>Details</th></tr></thead><tbody>" \
            "<tr><td><h3><a href='/table'>Independent table record</a></h3></td>" \
            "<td>Table information remains available.</td></tr></tbody></table>"
    with_url_page("https://publisher.example.test/", "<title>Records</title><main>#{cards}#{table}</main>") do |page|
      page.add_script_tag(content: fallback_card_text_probe_source)
      yield page
    end
  end

  it "reuses card text between the two scans but not across independent scans" do
    with_fallback_card_text_probe do |page|
      result = page.evaluate("fallbackCardTextProbe('ordinary')")
      expect(result.fetch("firstCalls")).to be > 0
      expect(result.fetch("secondCalls")).to eq(0)
      expect(result.fetch("cached")).to eq(result.fetch("independent"))
      expect(result.fetch("cached").map { |item| item.fetch("url") }).to include(
        *%w[one two three].map { |name| "https://publisher.example.test/#{name}" }
      )
      expect(result.fetch("firstDetail")).to include("Complete one description")
      expect(result.fetch("changed").first.fetch("detail")).to include("Changed source description")
      expect(result.fetch("unchangedRoot")).to be(true)
      expect(result.fetch("unchangedBody")).to be(true)
    end
  end

  it "keeps covered tables and supporting links independent from the text cache" do
    with_fallback_card_text_probe do |page|
      covered = page.evaluate("fallbackCardTextProbe('covered')")
      supporting = page.evaluate("fallbackCardTextProbe('supporting')")
      expect(covered.fetch("cached")).to eq(covered.fetch("independent"))
      expect(covered.fetch("cached").map { |item| item.fetch("url") }).not_to include("https://publisher.example.test/table")
      expect(supporting.fetch("cached")).to eq(supporting.fetch("independent"))
      expect(supporting.fetch("cached").map { |item| item.fetch("url") }).not_to include("https://publisher.example.test/one")
      expect([covered.fetch("unchangedRoot"), supporting.fetch("unchangedRoot")]).to eq([true, true])
      expect([covered.fetch("unchangedBody"), supporting.fetch("unchangedBody")]).to eq([true, true])
    end
  end
end
