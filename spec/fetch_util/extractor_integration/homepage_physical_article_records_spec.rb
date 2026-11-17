# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Homepage physical article records' do
  include_context 'extractor integration helpers'

  it 'retains visible physical event records with localized action links and repeated destinations' do
    html = <<~HTML
      <!doctype html><html><head><title>Public museum latest events</title></head><body>
        <main>
          <h1>Latest public events</h1>
          <p>Discover the current public programme and upcoming events across our galleries.</p>
          <section><h2>Exhibitions</h2>
            <a href="/shared">A longstanding exhibition with an existing destination</a>
          </section>
          <section><h2>Upcoming events</h2>
            <article class="event-card">
              <div>Monday 10:00</div><img src="/one.jpg" alt="A ceramic object">
              <h3>First independent museum event</h3>
              <a class="event-card__button" href="/one">Mehr Informationen</a>
              <span hidden>Hidden first detail</span>
              <details><summary>Public summary</summary><p>Closed disclosure secret</p></details>
              <nav>Navigation furniture</nav><button>Unrelated widget label</button>
              <form><span>Unrelated form label</span></form>
              <div role="toolbar">Unrelated toolbar label</div>
            </article>
            <article class="event-card">
              <div>Tuesday 11:00</div><img src="/two.jpg" alt="A painting">
              <h3>Second independent museum event</h3>
              <a class="event-card__button" href="/shared">Mehr Informationen</a>
            </article>
            <article class="event-card">
              <div>Wednesday 12:00</div><h3>Third independent museum event</h3>
              <a class="event-card__button" href="/shared">Mehr Informationen</a>
            </article>
            <article class="event-card">
              <div>Thursday 13:00</div><h3>Fourth independent museum event</h3>
              <a class="event-card__button" href="/four">More</a>
            </article>
            <article class="event-card" hidden>
              <h3>Hidden museum event</h3><a href="/hidden">Mehr Informationen</a>
            </article>
          </section>
        </main>
      </body></html>
    HTML

    with_url_page('https://museum.example.test/', html) do |page|
      before = page.evaluate('document.body.outerHTML')
      payload = FetchUtil::Extractor.new.extract(page)
      markdown = payload.fetch('markdown')
      expected = [
        'A longstanding exhibition with an existing destination',
        'Monday 10:00', 'A ceramic object', 'First independent museum event',
        'Tuesday 11:00', 'A painting', 'Second independent museum event',
        'Wednesday 12:00', 'Third independent museum event',
        'Thursday 13:00', 'Fourth independent museum event'
      ]
      positions = expected.map { |part| markdown.index(part) }

      expect(payload.fetch('contentType')).to eq('list')
      expect(positions).not_to include(nil)
      expect(positions).to eq(positions.sort)
      expect(markdown.scan('https://museum.example.test/shared').length).to eq(3)
      expect(markdown).to include('Public summary')
      expect(markdown).not_to include(
        'Hidden first detail', 'Closed disclosure secret', 'Hidden museum event',
        'Navigation furniture', 'Unrelated widget label', 'Unrelated form label', 'Unrelated toolbar label'
      )
      expect(page.evaluate('document.body.outerHTML')).to eq(before)
    end
  end

  def physical_article_ownership_probe
    root = ENV.fetch('FETCH_UTIL_BOUND_SOURCE_ROOT') { File.expand_path('../../..', __dir__) }
    directory = File.join(root, 'websieve')
    source = File.readlines(File.join(directory, 'manifest.txt'), chomp: true)
                 .reject { |name| name.empty? || name.start_with?('#') }
                 .map { |name| File.read(File.join(directory, name)) }.join("\n")
    raise 'private closure changed' unless source.scan('})(window);').length == 1

    source.sub('})(window);', <<~JS)
      window.physicalArticleOwnershipProbe = function(link) {
        var before = document.body.outerHTML;
        var result = homepageLeadPhysicalArticle(link);
        return {
          title: result && result.title,
          card: result && result.card.id,
          sourceUnchanged: before === document.body.outerHTML
        };
      };
      })(window);
    JS
  end

  it 'accepts only an unambiguous visible article and rejects unsafe or interface-owned records' do
    valid = '<article id="valid"><h3>Visible event title</h3><a class="event-card__button" href="/event">More</a></article>'
    cases = {
      'valid' => valid,
      'hidden' => valid.sub('<article ', '<article hidden '),
      'closed' => "<details><summary>Programme</summary>#{valid}</details>",
      'navigation' => "<nav>#{valid}</nav>",
      'form' => "<form>#{valid}</form>",
      'ambiguous-heading' => valid.sub('</h3>', '</h3><h3>Another title</h3>'),
      'ambiguous-destination' => valid.sub('</article>', '<a href="/other">Another link</a></article>'),
      'unsafe-destination' => valid.sub('href="/event"', 'href="javascript:alert(1)"'),
      'linked-heading' => valid.sub('<h3>Visible event title</h3>', '<h3><a href="/title">Visible event title</a></h3>'),
      'nested-record' => valid.sub('</article>', '<article><h3>Nested title</h3><a href="/nested">More</a></article></article>'),
      'hidden-heading' => valid.sub('<h3>', '<h3 hidden>'),
      'closed-link' => valid.sub('<a class=', '<details><summary>Open</summary><a class=').sub('</a>', '</a></details>')
    }

    cases.each do |name, material|
      with_url_page('https://museum.example.test/', "<main>#{material}</main>") do |page|
        page.add_script_tag(content: physical_article_ownership_probe)
        observation = page.evaluate('physicalArticleOwnershipProbe(document.querySelector("#valid > a") || document.querySelector("#valid a"))')

        expect(observation.fetch('sourceUnchanged')).to eq(true), name
        if name == 'valid'
          expect(observation).to include('title' => 'Visible event title', 'card' => 'valid')
        else
          expect(observation.fetch('title')).to be_nil, name
        end
      end
    end
  end

  def linked_article_ownership_probe
    root = ENV.fetch('FETCH_UTIL_BOUND_SOURCE_ROOT') { File.expand_path('../../..', __dir__) }
    directory = File.join(root, 'websieve')
    source = File.readlines(File.join(directory, 'manifest.txt'), chomp: true)
                 .reject { |name| name.empty? || name.start_with?('#') }
                 .map { |name| File.read(File.join(directory, name)) }.join("\n")
    raise 'private closure changed' unless source.scan('})(window);').length == 1

    source.sub('})(window);', <<~JS)
      window.linkedArticleOwnershipProbe = function(link) {
        var before = document.body.outerHTML;
        var result = homepageLeadLinkedArticle(link);
        return {
          title: result && result.title,
          card: result && result.card.id,
          sourceUnchanged: before === document.body.outerHTML
        };
      };
      })(window);
    JS
  end

  it 'retains independently owned linked-heading articles with shared destinations in source order' do
    records = [
      ['Monday 10:00', 'First event', '/shared', '/one.jpg'],
      ['Tuesday 11:00', 'Second event', '/shared', '/two.jpg'],
      ['Wednesday 12:00', 'Third event', '/three', '/three.jpg'],
      ['Thursday 13:00', 'Fourth event', '/four', '/four.jpg'],
      ['Friday 14:00', 'Fifth event', '/five', '/five.jpg']
    ].map do |date, title, href, image|
      <<~HTML
        <article class="event">
          <a href="#{href}">#{date}</a>
          <a href="#{href}"><img src="#{image}" alt="#{title} illustration"><h2>#{title}</h2></a>
          <span hidden>Hidden detail #{title}</span>
          <details><summary>Public summary #{title}</summary><p>Closed detail #{title}</p></details>
          <nav>Navigation furniture #{title}</nav>
        </article>
      HTML
    end.join
    html = <<~HTML
      <!doctype html><html><head><title>Latest public museum events</title></head><body>
        <main><h1>Latest public museum events</h1>
          <p>Discover the current public programme and upcoming events across the museum galleries.</p>
          <article class="page">#{records}</article>
        </main>
      </body></html>
    HTML

    with_url_page('https://museum.example.test/', html) do |page|
      before = page.evaluate('document.body.outerHTML')
      payload = FetchUtil::Extractor.new.extract(page)
      markdown = payload.fetch('markdown')
      expected = [
        'Monday 10:00', 'First event illustration', 'First event',
        'Tuesday 11:00', 'Second event illustration', 'Second event',
        'Wednesday 12:00', 'Third event illustration', 'Third event',
        'Thursday 13:00', 'Fourth event illustration', 'Fourth event',
        'Friday 14:00', 'Fifth event illustration', 'Fifth event'
      ]
      positions = expected.map { |part| markdown.index(part) }

      expect(payload.fetch('contentType')).to eq('list')
      expect(positions).not_to include(nil)
      expect(positions).to eq(positions.sort)
      expect(markdown.scan('https://museum.example.test/shared').length).to eq(4)
      expect(markdown).to include('Public summary First event')
      expect(markdown).not_to include('Hidden detail', 'Closed detail', 'Navigation furniture')
      expect(page.evaluate('document.body.outerHTML')).to eq(before)
    end
  end

  it 'proves linked-heading ownership without promoting ambiguous or interface material' do
    valid = '<article id="valid"><a href="/event">Monday 10:00</a>' \
            '<a href="/event"><img src="/event.jpg"><h2>Short event</h2></a></article>'
    peer = '<article><h2><a href="/peer">Independent peer</a></h2></article>'
    unsafe_peer = peer.sub('href="/peer"', 'href="javascript:alert(1)"')
    cases = {
      'standalone' => valid,
      'page-article-with-peer' => "<article>#{valid}#{peer}</article>",
      'page-article-without-peer' => "<article>#{valid}</article>",
      'hidden-peer' => "<article>#{valid}#{peer.sub("<article>", "<article hidden>")}</article>",
      'closed-peer' => "<article>#{valid}<details><summary>Closed</summary>#{peer}</details></article>",
      'navigation-peer' => "<article>#{valid}<nav>#{peer}</nav></article>",
      'navigation-peer-heading' => "<article>#{valid}#{peer.sub("<h2>", "<nav><h2>").sub("</h2>", "</h2></nav>")}</article>",
      'unsafe-peer' => "<article>#{valid}#{unsafe_peer}</article>",
      'hidden-card' => valid.sub('<article ', '<article hidden '),
      'closed-card' => "<details><summary>Programme</summary>#{valid}</details>",
      'navigation' => "<nav>#{valid}</nav>",
      'form' => "<form>#{valid}</form>",
      'different-destination' => valid.sub('<a href="/event"><img', '<a href="/other"><img'),
      'unsafe-destination' => valid.gsub('href="/event"', 'href="javascript:alert(1)"'),
      'ambiguous-heading' => valid.sub('</h2>', '</h2><h3>Another heading</h3>'),
      'hidden-heading' => valid.sub('<h2>', '<h2 hidden>'),
      'hidden-heading-link' => valid.sub('<a href="/event"><img', '<a hidden href="/event"><img'),
      'closed-heading-link' => valid.sub('<a href="/event"><img', '<details><summary>Open</summary><a href="/event"><img').sub('</h2></a>', '</h2></a></details>'),
      'interface-link' => valid.sub('<a href="/event">Monday 10:00</a>', '<nav><a href="/event">Monday 10:00</a></nav>'),
      'nested-record' => valid.sub('</article>', "#{peer}</article>"),
      'unlinked-heading' => valid.sub('<a href="/event"><img src="/event.jpg"><h2>Short event</h2></a>', '<h2>Short event</h2>')
    }

    with_url_page('https://museum.example.test/', '<html><body><main></main></body></html>') do |page|
      page.add_script_tag(content: linked_article_ownership_probe)
      cases.each do |name, fragment|
        observation = page.evaluate_func(<<~JS, fragment)
          fragment => {
            document.querySelector('main').innerHTML = fragment;
            return linkedArticleOwnershipProbe(document.querySelector('#valid a'));
          }
        JS

        expect(observation.fetch('sourceUnchanged')).to eq(true), name
        if %w[standalone page-article-with-peer].include?(name)
          expect(observation).to include('title' => 'Short event', 'card' => 'valid'), name
        else
          expect(observation.fetch('title')).to be_nil, name
        end
      end
    end
  end
end
