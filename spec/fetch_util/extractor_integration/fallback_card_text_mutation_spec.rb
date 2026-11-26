# frozen_string_literal: true

RSpec.describe "Fallback headline text after intervening mutations" do
  include_context "extractor integration helpers"

  def fallback_mutation_source
    root = File.expand_path("../../..", __dir__)
    paths = File.readlines(File.join(root, "websieve/manifest.txt"), chomp: true)
                .reject { |line| line.empty? || line.start_with?("#") }
    source = paths.map { |path| File.read(File.join(root, "websieve", path)) }.join("\n")
    source.sub("})(window);", <<~'JS')
      global.fallbackMutationProbe = function(mode) {
        return withComposedDomRead(function() {
          var root = document.querySelector("main").cloneNode(true);
          var summary = root.querySelector("article p.summary");
          var trigger = root.querySelector("#trigger");
          var importDescriptor = Object.getOwnPropertyDescriptor(Document.prototype, "importNode");
          var styleDescriptor = Object.getOwnPropertyDescriptor(window, "getComputedStyle");
          var originalImport = importDescriptor.value;
          var originalStyle = window.getComputedStyle;
          var observer = new MutationObserver(function() {});
          var changed = false;
          var imports = 0;
          var beforeBody = document.body.outerHTML;
          var beforeRoot = root.outerHTML;
          observer.observe(root, {subtree: true, childList: true, attributes: true, characterData: true});
          try {
            var items = extractListItems(root, {});
            var context = items.__fetchUtilFallbackContext;
            window.getComputedStyle = function(node) {
              if (mode === "visibility" && changed && node === summary) {
                return {display: "none", visibility: "visible", opacity: "1"};
              }
              return originalStyle.apply(this, arguments);
            };
            Object.defineProperty(Document.prototype, "importNode", Object.assign({}, importDescriptor, {
              value: function(node, deep) {
                if (node === trigger) {
                  imports += 1;
                  if (!changed) {
                    changed = true;
                    if (mode === "text") summary.textContent = "Revised description after the first scan.";
                  }
                }
                return originalImport.call(this, node, deep);
              }
            }));
            listDescriptionMarkdown(root);
            var changedBeforeFallback = changed;
            var fallback = extractFallbackHeadlineItems(root, context, items.__fetchUtilRepeatedRecordByLink);
            var record = fallback.find(function(item) {
              return item.url === "https://publisher.example.test/one";
            });
            return {
              detail: record && record.detail, changedBeforeFallback: changedBeforeFallback,
              imports: imports, mutations: observer.takeRecords().length,
              rootUnchanged: beforeRoot === root.outerHTML,
              bodyUnchanged: beforeBody === document.body.outerHTML
            };
          } finally {
            observer.disconnect();
            Object.defineProperty(Document.prototype, "importNode", importDescriptor);
            if (styleDescriptor) Object.defineProperty(window, "getComputedStyle", styleDescriptor);
            else delete window.getComputedStyle;
          }
        })({});
      };
      })(window);
    JS
  end

  def with_fallback_mutation_probe
    cards = %w[one two three].map do |name|
      "<article><h3><a href='/#{name}'>Independent #{name} record</a></h3>" \
        "<p class='summary'>Complete #{name} description with <a href='/reference-#{name}'>supporting reference</a>.</p>" \
        "<span class='category'>Category #{name}</span></article>"
    end.join
    introduction = "<p id='trigger'>Independent introduction with a <a href='/intro'>source reference</a> " \
                   "and enough clear prose to remain an authored introduction.</p>"
    with_url_page("https://publisher.example.test/", "<title>Records</title><main>#{introduction}#{cards}</main>") do |page|
      page.add_script_tag(content: fallback_mutation_source)
      yield page
    end
  end

  it "reads revised card text when description rendering mutates the working tree" do
    with_fallback_mutation_probe do |page|
      result = page.evaluate("fallbackMutationProbe('text')")
      expect(result.fetch("changedBeforeFallback")).to be(true)
      expect(result.fetch("imports")).to be > 0
      expect(result.fetch("mutations")).to be > 0
      expect(result.fetch("bodyUnchanged")).to be(true)
      expect(result.fetch("detail")).to include("Revised description after the first scan.")
      expect(result.fetch("detail")).not_to include("Complete one description")
    end
  end

  it "rechecks style-only visibility changes even without a DOM mutation" do
    with_fallback_mutation_probe do |page|
      result = page.evaluate("fallbackMutationProbe('visibility')")
      expect(result.fetch("changedBeforeFallback")).to be(true)
      expect(result.fetch("imports")).to be > 0
      expect(result.fetch("mutations")).to eq(0)
      expect(result.fetch("rootUnchanged")).to be(true)
      expect(result.fetch("bodyUnchanged")).to be(true)
      expect(result.fetch("detail")).to include("Category one")
      expect(result.fetch("detail")).not_to include("Complete one description")
    end
  end
end
