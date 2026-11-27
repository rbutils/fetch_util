# frozen_string_literal: true

RSpec.describe "FetchUtil extractor integration - supporting card links" do
  include_context "extractor integration helpers"

  def render_supporting_cards(cards)
    with_url_page("https://articles.example/", "<main><h1>Latest articles</h1>#{cards}</main>") do |page|
      root = File.expand_path("../../..", __dir__)
      source = File.readlines(File.join(root, "websieve/manifest.txt"), chomp: true).reject(&:empty?).map do |entry|
        File.read(File.join(root, "websieve", entry))
      end.join("\n").sub("})(window);", "global.supportingClone = visibleListClone; " \
                                           "global.supportingItems = extractListItems; " \
                                            "global.supportingImageTitleCard = genericListImageTitleCard; " \
                                            "global.supportingProof = genericListSupportingCard; " \
                                            "global.supportingDescriptionValues = listDescriptionItemValues; " \
                                            "global.supportingDescription = listDescriptionMarkdown; " \
                                            "global.supportingSupplemental = listSupplementalDetail; " \
                                            "global.supportingContextValues = listItemContextValues; " \
                                           "global.supportingText = listTextWithReferences; " \
                                           "global.supportingMarkdown = listMarkdown; " \
                                           "global.supportingTrackingAliasKey = listTrackingAliasKey; " \
                                           "global.supportingExactPrimaryAliasDetail = listExactPrimaryAliasDetail; })(window);")
      page.add_script_tag(content: source)
      page.evaluate(<<~JS)
        (() => {
          const main = document.querySelector('main'), original = main.outerHTML;
          const items = supportingItems(supportingClone(main));
          const firstStory = main.querySelector('.story');
          const firstStoryLink = firstStory && firstStory.querySelector('h1 a[href], h2 a[href], h3 a[href], h4 a[href]');
          const primaryUrls = new Set(items.map(item => item.url).filter(Boolean));
          const firstStoryItem = firstStoryLink && items.find(item => item.url === firstStoryLink.href);
          const firstStoryDescriptionValues = firstStoryItem && supportingDescriptionValues(firstStoryItem, primaryUrls);
          const collection = main.querySelector('.card-grid');
          const collectionLink = collection && collection.querySelector('a[href]');
          const collectionDescriptionValues = collectionLink && supportingDescriptionValues({
            text: collectionLink.textContent, url: collectionLink.href, card: collection, contentCard: null
          });
          const postbody = main.querySelector('.postbody');
          const detached = postbody && postbody.cloneNode(true);
          const detachedReference = detached && detached.querySelector('p a[href]');
          const supplementalCard = main.querySelector('[data-supporting-fixture]');
          const supplementalContent = supplementalCard && supplementalCard.querySelector('.postbody');
          const supplementalPrimary = supplementalContent && supplementalContent.querySelector('h2 a[href]');
          const supplementalItem = supplementalPrimary && {text: supplementalPrimary.textContent,
            url: supplementalPrimary.href, card: supplementalCard, contentCard: supplementalContent};
          const headingFixture = main.querySelector('[data-heading-reference]');
          const headingPrimary = headingFixture && headingFixture.querySelector('[data-primary]');
          const headingItem = headingPrimary && {text: headingPrimary.textContent, url: headingPrimary.href,
            card: headingFixture, sourceNode: headingPrimary};
          const headingPrimaryUrls = headingFixture && new Set(Array.from(headingFixture.querySelectorAll('a[href]'),
            link => link.href));
          const aliasItem = {
            text: 'Archive record', url: 'https://articles.example/archive?utm_medium=primary',
            detail: '[Archive record](https://articles.example/archive?utm_source=duplicate)'
          };
          const distinctAliasItem = Object.assign({}, aliasItem, {
            detail: '[Archive coverage](https://articles.example/archive?utm_source=angle)'
          });
          const distinctQueryItem = Object.assign({}, aliasItem, {
            url: 'https://articles.example/archive?page=1&utm_medium=primary',
            detail: '[Archive record](https://articles.example/archive?page=2&utm_source=duplicate)'
          });
          const duplicateAliasCard = document.createElement('a');
          duplicateAliasCard.href = 'https://articles.example/archive?utm_source=duplicate';
          duplicateAliasCard.textContent = 'Archive record';
          const distinctAliasCard = duplicateAliasCard.cloneNode(true);
          distinctAliasCard.href = 'https://articles.example/archive?utm_source=angle';
          distinctAliasCard.textContent = 'Archive coverage';
          const authorReference = main.querySelector('.author a[href]');
          const aggregateShortTitle = main.querySelector('[data-aggregate-short-title]');
          const unsafeReference = document.createElement('a');
          unsafeReference.href = 'https://fixture-user:fixture-secret@example.net/private';
          unsafeReference.textContent = 'private label';
          const supportingCache = new WeakMap();
          let supportingQueries = 0;
          const querySelectorAll = detached && detached.querySelectorAll;
          const querySelector = detached && detached.querySelector;
          if (detached) detached.querySelectorAll = function(selector) {
            supportingQueries += 1;
            return querySelectorAll.call(this, selector);
          };
          if (detached) detached.querySelector = function(selector) {
            supportingQueries += 1;
            return querySelector.call(this, selector);
          };
          const detachedSupporting = detached && !!supportingProof(detachedReference, detached, supportingCache);
          const firstSupportingQueries = supportingQueries;
          if (detached) supportingProof(detachedReference, detached, supportingCache);
          return {items: items.map(item => ({text: item.text, url: item.url})),
                  markdown: supportingMarkdown(items), detachedSupporting: detachedSupporting,
                  description: supportingDescription(main, items, {includeInlineProse: true,
                    preserveTextLengths: true, preserveUnrepresentedText: true}),
                  supportingQueryCounts: [firstSupportingQueries, supportingQueries],
                  firstStoryDescriptionValues: firstStoryDescriptionValues,
                  collectionDescriptionValues: collectionDescriptionValues,
                  rootReference: authorReference && supportingText(authorReference),
                  aggregateShortClaim: aggregateShortTitle && !!supportingImageTitleCard(aggregateShortTitle),
                  unsafeRootReference: supportingText(unsafeReference),
                   supplementalText: supplementalContent && supportingText(supplementalContent),
                   supplemental: supplementalItem && supportingSupplemental(supplementalItem, [], supplementalCard),
                   headingSupplemental: headingItem && supportingSupplemental(headingItem, [], headingFixture,
                     headingPrimaryUrls),
                   duplicateAliasContext: supportingContextValues(aliasItem, new Set()),
                   distinctAliasContext: supportingContextValues(distinctAliasItem, new Set()),
                   distinctQueryContext: supportingContextValues(distinctQueryItem, new Set()),
                   unsafeAliasKey: supportingTrackingAliasKey('https://user:secret@articles.example/archive?utm_source=duplicate'),
                   malformedAliasMatch: supportingExactPrimaryAliasDetail('[Archive record](not a URL)', aliasItem),
                   unsafeAliasMatch: supportingExactPrimaryAliasDetail(
                     '[Archive record](https://user:secret@articles.example/archive?utm_source=duplicate)', aliasItem),
                   duplicateAliasCard: supportingSupplemental(aliasItem, [], duplicateAliasCard),
                   distinctAliasCard: supportingSupplemental(aliasItem, [], distinctAliasCard),
                   unchanged: main.outerHTML === original};
        })()
      JS
    end
  end

  it "keeps all supporting references in their primary records without promoting them" do
    cards = 125.times.map do |index|
      <<~HTML
        <div class="story">
          <div class="postbody"><h2><a href="/articles/#{index}">Article #{index}</a></h2>
          <p>Summary #{index} cites <a href="/evidence/#{index}">evidence #{index}</a>.</p>
          <p>Additional statement #{index} with <a href="/details/#{index}">details #{index}</a>.</p></div>
          <div class="author"><a href="/authors/#{index}">Author #{index}</a></div>
          <div class="category"><a href="/topics/#{index}">Topic #{index}</a></div>
        </div>
      HTML
    end.join
    result = render_supporting_cards(cards)
    expect(result.fetch("items")).to eq(125.times.map do |index|
      { "text" => "Article #{index}", "url" => "https://articles.example/articles/#{index}" }
    end)
    expect(result.fetch("detachedSupporting")).to be(true)
    expect(result.fetch("supportingQueryCounts").first).to be > 0
    expect(result.fetch("supportingQueryCounts").last).to eq(result.fetch("supportingQueryCounts").first)
    expect(result.fetch("rootReference")).to eq("[Author 0](https://articles.example/authors/0)")
    expect(result.fetch("unsafeRootReference")).to eq("private label")
    (0...125).each do |index|
      line = result.fetch("markdown").lines.fetch(index)
      expect(line).to include("[evidence #{index}](https://articles.example/evidence/#{index})")
      expect(line).to include("[details #{index}](https://articles.example/details/#{index})")
      expect(line).to include("[Author #{index}](https://articles.example/authors/#{index})")
      expect(line).to include("[Topic #{index}](https://articles.example/topics/#{index})")
      expect(line).not_to include("Summary #{(index + 1) % 125}")
    end
    expect(result.fetch("unchanged")).to be(true)
    expect(result.fetch("firstStoryDescriptionValues").join(" ")).to include(
      "Summary 0 cites evidence 0", "Additional statement 0 with details 0"
    )
  end

  it "keeps supporting lists inside their primary record" do
    card = <<~HTML
      <div class="story" data-supporting-fixture><div class="postbody">
        <h2><a href="/articles/primary">Primary article title</a></h2>
        <p>Article introduction with enough material to establish this record.</p>
        <ul><li><a href="/sources/one">First source</a></li><li><a href="/sources/two">Second source</a></li></ul>
      </div></div>
    HTML
    result = render_supporting_cards(card)
    expect(result.fetch("supplementalText")).to include("First source", "Second source")
    expect(result.fetch("supplemental")).to include(
      "[First source](https://articles.example/sources/one)",
      "[Second source](https://articles.example/sources/two)"
    )
  end

  it "keeps local heading destinations even when they are primary records elsewhere" do
    cards = <<~HTML
      <div class="story" data-heading-reference>
        <h3><a href="/category">Category</a><span> » </span>
        <a data-primary href="/today">Today's record</a><span> » </span>
        <a href="/archive">Archive record</a></h3>
      </div>
    HTML
    result = render_supporting_cards(cards)
    expect(result.fetch("headingSupplemental")).to eq(
      "[Category](https://articles.example/category) » » [Archive record](https://articles.example/archive)"
    )
    expect(result.fetch("duplicateAliasContext")).to eq([])
    expect(result.fetch("distinctAliasContext")).to eq(
      ["[Archive coverage](https://articles.example/archive?utm_source=angle)"]
    )
    expect(result.fetch("distinctQueryContext")).to eq(
      ["[Archive record](https://articles.example/archive?page=2&utm_source=duplicate)"]
    )
    expect(result.fetch("unsafeAliasKey")).to eq("")
    expect(result.fetch("malformedAliasMatch")).to be(false)
    expect(result.fetch("unsafeAliasMatch")).to be(false)
    expect(result.fetch("duplicateAliasCard")).to eq("")
    expect(result.fetch("distinctAliasCard")).to eq("Archive coverage")
    expect(result.fetch("unchanged")).to be(true)
  end

  it "does not restore globally represented links from navigation headings" do
    variants = [
      ["nav", "", "/archive", ""],
      ["div", 'role="Navigation tablist"', "/archive", ""],
      ["div", "", "https://external.example/archive", ""],
      ["div", "", "/archive", " explanatory prose "]
    ]
    variants.each do |tag, attributes, archive_url, prose|
      cards = <<~HTML
        <#{tag} class="story" data-heading-reference #{attributes}>
          <h3><a href="/category">Category</a><span> » </span>
          <a data-primary href="/today">Today's record</a>#{prose}<span> » </span>
          <a href="#{archive_url}">Archive record</a></h3>
        </#{tag}>
      HTML
      result = render_supporting_cards(cards)
      expected = prose.empty? ? "Category » » Archive record" : "Category » #{prose.strip} » Archive record"
      expect(result.fetch("headingSupplemental")).to eq(expected)
      expect(result.fetch("unchanged")).to be(true)
    end
  end

  it "keeps prose interaction references local without repeating their paragraphs" do
    cards = <<~HTML
      <article class="story"><h2><a href="/articles/first">First article title</a></h2>
      <p>Background already covers <a href="/articles/second">the second article</a> in this collection.</p>
      <p>Discussion continues in <a href="/comments/visible">this visible comment</a> with material context.</p></article>
      <article class="story"><h2><a href="/articles/second">Second article title</a></h2>
      <p>Independent material summary for the second article.</p></article>
    HTML
    result = render_supporting_cards(cards)
    expect(result.fetch("description")).not_to include("Background already covers", "Discussion continues")
    expect(result.fetch("markdown")).to include("[this visible comment](https://articles.example/comments/visible)")
    expect(result.fetch("markdown").scan("Background already covers").length).to eq(1)
    expect(result.fetch("markdown").scan("Discussion continues").length).to eq(1)
  end

  it "does not let a collection wrapper claim its linked card peers" do
    cards = <<~HTML
      <div class="card-grid">
        <a class="card-grid-card" href="/articles/first"><h3>First linked card</h3><p>First summary.</p></a>
        <a class="card-grid-card" href="/articles/second"><h3>Second linked card</h3><p>Second summary.</p></a>
        <a class="card-grid-card" href="/articles/third"><h3>Third linked card</h3><p>Third summary.</p></a>
      </div>
    HTML
    result = render_supporting_cards(cards)
    expected = [
      { "text" => "First linked card", "url" => "https://articles.example/articles/first" },
      { "text" => "Second linked card", "url" => "https://articles.example/articles/second" },
      { "text" => "Third linked card", "url" => "https://articles.example/articles/third" }
    ]
    expect(result.fetch("items")).to eq(expected)
    expect(result.fetch("collectionDescriptionValues").join(" ")).not_to include("Second summary")
  end

  it "keeps short titles when repeated image cards prove their descriptive fields" do
    titles = %w[AI Shift] + 10.times.map { |index| "Collection #{index + 1}" }
    cards = titles.map.with_index do |title, index|
      <<~HTML
        <div class="project-cover-root">
          <picture><img src="https://images.example/#{index}.jpg" alt="#{title}" width="160" height="90"></picture>
          <a class="promo-card-cover" href="/resources/#{index}?tracking_source=grid&amp;l=#{index}" title="Open #{title}"></a>
          <div class="promo-card-content">
            <h3 class="promo-card-title"><a href="/resources/#{index}">#{title}</a></h3>
            <p>Material guidance owned by #{title.downcase}.</p>
          </div>
        </div>
      HTML
    end.join
    cards += <<~HTML
      <article><h3><a href="/related">Related</a></h3>
      <p>This unpaired short record must not lower the generic threshold.</p></article>
    HTML
    result = render_supporting_cards(cards)
    expect(result.fetch("items")).to eq(titles.map.with_index do |title, index|
      { "text" => title, "url" => "https://articles.example/resources/#{index}" }
    end)
  end

  it "avoids scanning images and destinations after an aggregate title proof fails" do
    cards = 3.times.map do |index|
      <<~HTML
        <div class="project-cover-root" id="project-#{index}">
          <img src="https://images.example/#{index}.jpg" alt="">
          <a href="/resources/#{index}?view=cover"></a>
          <h3 class="project-title"><a href="/resources/#{index}">AI</a></h3>
        </div>
      HTML
    end.join
    extras = 120.times.map { |index| %(<a href="/extra/#{index}"><img src="/extra-#{index}.jpg" alt=""></a>) }.join
    html = "<main id='aggregate'>#{cards}#{extras}</main>"
    with_url_page("https://articles.example/", html) do |page|
      source_root = File.expand_path("../../..", __dir__)
      source = File.readlines(File.join(source_root, "websieve/manifest.txt"), chomp: true)
                   .reject { |line| line.empty? || line.start_with?("#") }
                   .map { |entry| File.read(File.join(source_root, "websieve", entry)) }.join("\n")
      source = source.sub("})(window);", <<~'JS')
        global.imageTitleSearchProbe = function() {
          var root = document.querySelector('#aggregate');
          var links = Array.from(root.querySelectorAll('.project-title a'));
          var owners = links.map(function(link) {
            var owner = genericListImageTitleCard(link);
            return owner && owner.id;
          });
          var count = 0, hidden = listCardNodeHidden;
          listCardNodeHidden = function(node) {
            count++;
            return hidden.apply(this, arguments);
          };
          try {
            var main = document.createElement('main');
            main.innerHTML = '<h1><a id="probe" href="/probe">AI</a></h1>' +
              '<h2><a href="/other-one">Other first title</a></h2>' +
              '<h2><a href="/other-two">Other second title</a></h2>' +
              root.innerHTML;
            document.body.appendChild(main);
            var probe = genericListImageTitleCard(main.querySelector('#probe'));
            main.remove();
            var beforeMutation = owners.slice();
            root.querySelector('#project-0 img').hidden = true;
            var hiddenOwner = genericListImageTitleCard(links[0]);
            root.querySelector('#project-0 img').hidden = false;
            var restoredOwner = genericListImageTitleCard(links[0]);
            return {owners: beforeMutation, aggregateClaim: !!probe, hiddenCalls: count,
              hiddenOwner: hiddenOwner && hiddenOwner.id, restoredOwner: restoredOwner && restoredOwner.id};
          } finally {
            listCardNodeHidden = hidden;
          }
        };
        })(window);
      JS
      page.add_script_tag(content: source)
      before = page.evaluate("document.body.innerHTML")
      result = page.evaluate("imageTitleSearchProbe()")
      expect(result.fetch("owners")).to eq(%w[project-0 project-1 project-2])
      expect(result.fetch("aggregateClaim")).to be(false)
      expect(result.fetch("hiddenCalls")).to be < 400
      expect(result.fetch("hiddenOwner")).to be_nil
      expect(result.fetch("restoredOwner")).to eq("project-0")
      expect(page.evaluate("document.body.innerHTML")).to eq(before)
    end
  end

  it "keeps short single-link headings in independently wrapped semantic sibling records" do
    cards = 3.times.map do |index|
      <<~HTML
        <div class="wrapper"><article><h3><a href="/records/#{index}">Record #{index}</a></h3></article></div>
      HTML
    end.join
    result = render_supporting_cards(cards)
    expect(result.fetch("items").map { |item| item.fetch("url") }).to eq(
      3.times.map { |index| "https://articles.example/records/#{index}" }
    )
  end

  it "does not let a short nested title claim an aggregate image-card owner" do
    cards = 3.times.map do |index|
      <<~HTML
        <article class="result-card">
          <img src="https://images.example/group-#{index}.jpg" alt="Category #{index + 1}">
          <h3 class="result-title"><a data-aggregate-short-title href="/groups/#{index}">AI</a></h3>
          <div class="subcategories">
            <h4 class="subcategory-title"><a href="/groups/#{index}/alpha">Alpha category #{index + 1}</a></h4>
            <h4 class="subcategory-title"><a href="/groups/#{index}/beta">Beta category #{index + 1}</a></h4>
          </div>
        </article>
      HTML
    end.join
    result = render_supporting_cards(cards)
    expect(result.fetch("aggregateShortClaim")).to be(false)
  end

  it "keeps unsafe and hidden supporting destinations out of rendered output" do
    cards = 6.times.map do |index|
      <<~HTML
        <article class="story"><h2><a href="/articles/#{index}">Article #{index}</a></h2>
        <p>Public <a href="/references/#{index}">reference #{index}</a>,
        <a href="https://fixture-user:fixture-secret@example.net/private">private label</a> and
        <a href="javascript:void(0)">local action</a>.</p>
        <p hidden>Hidden <a href="https://hidden.example/#{index}">hidden reference</a>.</p></article>
      HTML
    end.join
    result = render_supporting_cards(cards)
    expect(result.fetch("items").length).to eq(6)
    expect(result.fetch("markdown")).not_to include("fixture-secret", "javascript:", "hidden.example", "hidden reference")
    (0...6).each do |index|
      expect(result.fetch("markdown")).to include("[reference #{index}](https://articles.example/references/#{index})")
      expect(result.fetch("markdown")).to include("private label", "local action")
    end
  end
end
