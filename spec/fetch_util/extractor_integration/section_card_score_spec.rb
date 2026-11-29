# frozen_string_literal: true

require "support/extractor_integration_helpers"

RSpec.describe "section card score selection" do
  include_context "extractor integration helpers"
  include_context "isolated extractor browser"

  it "ranks candidates while preserving evaluation order and final re-evaluation" do
    root = File.expand_path("../../..", __dir__)
    source = File.read(File.join(root, "websieve/extractors/lists/generic/records/card_evidence.js"))
    start = source.index("  function sectionCardCandidate(card, options) {")
    finish = source.index("\n  function completeCardText(", start) if start
    raise "sectionCardCandidate boundaries not found" unless start && finish && finish > start

    helper = source[start...finish]
    with_url_page("https://publisher.example/", "<html><body></body></html>") do |page|
      results = page.evaluate(<<~JAVASCRIPT)
        (() => {
          function run(scores, options = {}) {
            const calls = [];
            const links = scores.map((score, index) => ({
              id: index, score,
              matches: () => false,
              closest: selector => options.heading === index && selector === "h1, h2, h3, h4" ? {} : null,
              querySelector: () => null
            }));
            const card = {
              matches: () => false,
              querySelectorAll: () => [],
              closest: () => options.ancestor || null
            };
            const context = { anchorIndices: new WeakMap(links.map((link, i) => [link, i])) };
            const listPageContext = () => context;
            const genericListCardSelector = () => ".card";
            const genericListNestedCard = () => false;
            const genericListNestedCardReplaces = () => false;
            const cardOwnedNodes = (_card, selector) => selector === "a[href]" ? links : [{}];
            const genericListDirectAnchorCard = () => false;
            const sectionDescriptiveListRecord = () => null;
            const listLinkCandidate = (link, owner, receivedContext, unsafe) => {
              if (owner !== card || receivedContext !== context || unsafe !== true) {
                throw new Error("candidate arguments changed");
              }
              calls.push(link ? link.id : "no-link");
              if (!link || link.score == null) return null;
              return { rankScore: link.score, evaluation: calls.length };
            };
            const listCardRoot = () => card;
            const genericListLinkGroup = () => null;
            const addCardContext = () => {};
            #{helper}
            const result = sectionCardCandidate(card, { listContext: context, ancestorLink: true });
            return {
              selected: result ? result.sourceNode.id : null,
              evaluation: result ? result.evaluation : null,
              calls,
              nullResult: result === null,
              ancestorIdentity: options.ancestor ? !!result && result.sourceNode === options.ancestor : null
            };
          }
          return [
            run([10, 900, null, 20]),
            run([null, 30, 30]),
            run([900, 10]),
            run([null, null]),
            run([null], { ancestor: { id: "ancestor", score: 20 } }),
            run([10, 900], { heading: 0 })
          ];
        })()
      JAVASCRIPT

      expect(results).to eq(
        [
          { "selected" => 1, "evaluation" => 5, "calls" => [0, 1, 2, 3, 1], "nullResult" => false, "ancestorIdentity" => nil },
          { "selected" => 1, "evaluation" => 4, "calls" => [0, 1, 2, 1], "nullResult" => false, "ancestorIdentity" => nil },
          { "selected" => 0, "evaluation" => 3, "calls" => [0, 1, 0], "nullResult" => false, "ancestorIdentity" => nil },
          { "selected" => nil, "evaluation" => nil, "calls" => [0, 1, "no-link"], "nullResult" => true, "ancestorIdentity" => nil },
          { "selected" => "ancestor", "evaluation" => 2, "calls" => [0, "ancestor"], "nullResult" => false, "ancestorIdentity" => true },
          { "selected" => 0, "evaluation" => 1, "calls" => [0], "nullResult" => false, "ancestorIdentity" => nil }
        ]
      )
    end
  end
end
