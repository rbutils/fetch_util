# frozen_string_literal: true

require "support/extractor_integration_helpers"

RSpec.describe "section card ranking in a browser" do
  include_context "extractor integration helpers"
  include_context "isolated extractor browser"

  it "selects the highest real anchor score regardless of document order" do
    root = File.expand_path("../../..", __dir__)
    source = File.readlines(File.join(root, "websieve/manifest.txt"), chomp: true)
                 .reject { |line| line.empty? || line.start_with?("#") }
                 .map { |path| File.read(File.join(root, "websieve", path)) }.join("\n")
    outro = File.read(File.join(root, "websieve/99_outro.js"))
    source = source.delete_suffix(outro) + <<~JS + outro
      global.__sectionScore = function() {
        var card = document.querySelector("article");
        var context = listPageContext();
        var links = Array.from(card.querySelectorAll("a[href]"));
        var scores = links.map(function(link) {
          var candidate = listLinkCandidate(link, card, context, true);
          return candidate && candidate.rankScore;
        });
        var selected = sectionCardCandidate(card, { listContext: context });
        return { scores: scores, selected: selected && links.indexOf(selected.sourceNode) };
      };
    JS
    links = [
      '<a href="/news/one">A short but acceptable headline</a>',
      '<a href="/news/two">An independently reported significantly longer headline about a material event</a>'
    ]
    [links, links.reverse].each do |ordered|
      html = "<main><article>#{ordered.join}<p>Independent material description.</p></article></main>"
      with_url_page("https://publisher.example/", html) do |page|
        inject_standalone_extractor(page, reader_mode: true)
        page.add_script_tag(content: source)
        before = page.evaluate("document.body.outerHTML")
        result = page.evaluate("window.__sectionScore()")
        expect(result.fetch("scores")).to all(be_a(Numeric))
        expect(result.fetch("scores").uniq.size).to eq(2)
        expect(result.fetch("selected")).to eq(result.fetch("scores").index(result.fetch("scores").max))
        expect(page.evaluate("document.body.outerHTML")).to eq(before)
      end
    end
  end
end
