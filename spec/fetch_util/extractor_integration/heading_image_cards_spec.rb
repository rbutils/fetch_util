# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Heading and image card ownership' do
  include_context 'extractor integration helpers'

  def card(title, slug, extra = '')
    <<~HTML
      <div>
        <a aria-hidden="true" href="/stories/#{slug}"><img src="/#{slug}.jpg" alt="#{title} image"></a>
        <div><a href="/news/">News</a><a href="/topics/#{slug}">#{slug} topic</a>
        <h2><a href="/stories/#{slug}">#{title}</a></h2>
        <time datetime="2026-10-20">20 October 2026</time>#{extra}</div>
      </div>
    HTML
  end

  def install_card_probe(page)
    inject_standalone_extractor(page)
    root = File.expand_path('../../..', __dir__)
    source = File.readlines(File.join(root, 'websieve/manifest.txt'), chomp: true)
                 .reject { |path| path.empty? || path.start_with?('#') }
                 .map { |path| File.read(File.join(root, 'websieve', path)) }.join("\n")
    ending = '})(window);'
    raise 'unexpected bundle ending' unless source.scan(ending).length == 1

    source = source.sub(ending, <<~JAVASCRIPT)
      window.cardOwnershipProbe = function() {
        return Array.from(document.querySelectorAll('h2 a')).map(function(link) {
          var owner = genericListHeadingImageCard(link);
          return owner ? owner.textContent : 'NO_OWNER';
        });
      };
      window.collectionTitleOwnerProbe = function() {
        var link = document.querySelector('#collection-title');
        var owner = listCardRoot(link, document.querySelector('#collection'));
        return owner && owner.textContent;
      };
      #{ending}
    JAVASCRIPT
    page.add_script_tag(content: source)
  end

  it 'identifies each image and heading owner without crossing into its peers' do
    html = <<~HTML
      <html><head><title>Editorial collection</title></head><body><main>
      <h1>Editorial collection</h1><section><div class="grid">
      #{card("First selected headline about local artwork", "first", "<p>First original description remains here.</p>")}
      #{card("Second selected headline about visual design", "second")}
      #{card("Third selected headline about creative culture", "third")}
      </div></section></main></body></html>
    HTML
    with_url_page('https://editorial.example.test/', html) do |page|
      before = page.evaluate('document.body.outerHTML')
      install_card_probe(page)
      owners = page.evaluate('window.cardOwnershipProbe()')
      expect(owners.length).to eq(3)
      expect(owners[0]).to include('First original description remains here.', 'first topic')
      expect(owners[0]).not_to include('Second selected headline', 'Third selected headline')
      expect(owners[1]).to include('Second selected headline', 'second topic')
      expect(owners[2]).to include('Third selected headline', 'third topic')
      expect(page.evaluate('document.body.outerHTML')).to eq(before)
    end
  end

  it 'does not treat an unrelated image or another heading as the card owner' do
    html = <<~HTML
      <html><body><main>
      <div><a href="/other"><img src="/other.jpg"></a><h2><a href="/one">One title</a></h2></div>
      <div><a href="/two"><img src="/two.jpg"></a><h2><a href="/two">Two title</a></h2>
      <h3>Additional section</h3></div>
      </main></body></html>
    HTML
    with_page(html) do |page|
      install_card_probe(page)
      expect(page.evaluate('window.cardOwnershipProbe()')).to eq(%w[NO_OWNER NO_OWNER])
    end
  end

  it 'retains a description outside the immediate image and heading wrapper' do
    html = <<~HTML
      <html><body><main><section><div class="card">
      <div><a href="/one"><img src="/one.jpg"></a><h2><a href="/one">One title</a></h2></div>
      <p>Original description belonging to the first article.</p>
      </div><div class="card">
      <div><a href="/two"><img src="/two.jpg"></a><h2><a href="/two">Two title</a></h2></div>
      <p>Original description belonging to the second article.</p>
      </div></section></main></body></html>
    HTML
    with_url_page('https://editorial.example.test/', html) do |page|
      install_card_probe(page)
      owners = page.evaluate('window.cardOwnershipProbe()')
      expect(owners[0]).to include('Original description belonging to the first article.')
      expect(owners[0]).not_to include('Original description belonging to the second article.')
    end
  end

  it 'retains a description in an unclassed enclosing card' do
    html = <<~HTML
      <html><body><main><section><div>
      <div><a href="/one"><img src="/one.jpg"></a><h2><a href="/one">One title</a></h2></div>
      <p>Original description belonging to the first article.</p>
      </div><div>
      <div><a href="/two"><img src="/two.jpg"></a><h2><a href="/two">Two title</a></h2></div>
      <p>Original description belonging to the second article.</p>
      </div></section></main></body></html>
    HTML
    with_url_page('https://editorial.example.test/', html) do |page|
      install_card_probe(page)
      owners = page.evaluate('window.cardOwnershipProbe()')
      expect(owners[0]).to include('Original description belonging to the first article.')
      expect(owners[0]).not_to include('Original description belonging to the second article.')
    end
  end

  it 'does not attach a section introduction to its sole card' do
    html = <<~HTML
      <html><body><main>
      <section><p>First section introduction.</p>#{card("First title", "first")}</section>
      <section><p>Second section introduction.</p>#{card("Second title", "second")}</section>
      </main></body></html>
    HTML
    with_url_page('https://editorial.example.test/', html) do |page|
      install_card_probe(page)
      owners = page.evaluate('window.cardOwnershipProbe()')
      expect(owners[0]).to include('First title')
      expect(owners[0]).not_to include('First section introduction.', 'Second title')
    end
  end

  it 'retains a description when each semantic section is a card' do
    html = <<~HTML
      <html><body><main><div>
      <section><div><a href="/one"><img src="/one.jpg"></a><h2><a href="/one">One title</a></h2></div>
      <p>First section card description.</p></section>
      <section><div><a href="/two"><img src="/two.jpg"></a><h2><a href="/two">Two title</a></h2></div>
      <p>Second section card description.</p></section>
      </div></main></body></html>
    HTML
    with_url_page('https://editorial.example.test/', html) do |page|
      install_card_probe(page)
      owners = page.evaluate('window.cardOwnershipProbe()')
      expect(owners[0]).to include('First section card description.')
      expect(owners[0]).not_to include('Second section card description.')
    end
  end

  it 'retains the enclosing semantic article and its description' do
    html = <<~HTML
      <html><body><main><article>
      <div><a href="/one"><img src="/one.jpg"></a><h2><a href="/one">One title</a></h2></div>
      <p>Article description remains attached.</p>
      </article><article>
      <div><a href="/two"><img src="/two.jpg"></a><h2><a href="/two">Two title</a></h2></div>
      <p>Other description remains separate.</p>
      </article></main></body></html>
    HTML
    with_url_page('https://editorial.example.test/', html) do |page|
      install_card_probe(page)
      owners = page.evaluate('window.cardOwnershipProbe()')
      expect(owners[0]).to include('Article description remains attached.')
      expect(owners[0]).not_to include('Other description remains separate.')
    end
  end

  it 'does not assign a collection of separate cards to its linked section heading' do
    html = <<~HTML
      <html><body><main><div id="collection">
      <div><h2><a id="collection-title" href="/latest">Latest stories</a></h2></div>
      #{card("First selected headline about local artwork", "first")}
      #{card("Second selected headline about visual design", "second")}
      </div></main></body></html>
    HTML
    with_url_page('https://editorial.example.test/', html) do |page|
      install_card_probe(page)
      owner = page.evaluate('window.collectionTitleOwnerProbe()')
      expect(owner).to include('Latest stories')
      expect(owner).not_to include('First selected headline', 'Second selected headline')
    end
  end

  it 'preserves a section introduction and independent cards in extracted output' do
    html = <<~HTML
      <!doctype html><html><head><title>Editorial collection</title></head><body><main>
      <h1>Editorial collection</h1><section><div id="collection">
      <div><h2><a href="/latest">Latest stories</a></h2></div>
      <p>Our editors introduce this collection with a complete original paragraph.</p>
      #{(1..8).map { |i| card("Independent selected headline number #{i} with original reporting", "story-#{i}") }.join}
      </div></section></main></body></html>
    HTML
    with_url_page('https://editorial.example.test/', html) do |page|
      before = page.evaluate('document.body.outerHTML')
      payload = extract(page)
      markdown = payload.fetch('markdown')
      expect(markdown).to include('Our editors introduce this collection with a complete original paragraph.')
      (1..8).each { |i| expect(markdown).to include("Independent selected headline number #{i} with original reporting") }
      expect(page.evaluate('document.body.outerHTML')).to eq(before)
    end
  end
end
