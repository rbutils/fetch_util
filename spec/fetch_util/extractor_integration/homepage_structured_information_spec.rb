# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Homepage structured information' do
  include_context 'extractor integration helpers'

  def structured_information_probe
    root = File.expand_path('../../..', __dir__)
    directory = File.join(root, 'websieve')
    source = File.readlines(File.join(directory, 'manifest.txt'), chomp: true)
                 .reject { |name| name.empty? || name.start_with?('#') }
                 .map { |name| File.read(File.join(directory, name)) }.join("\n")
    raise 'private closure changed' unless source.scan('})(window);').length == 1

    source.sub('})(window);', <<~JS)
      window.structuredInformationProbe = function(root) {
        var before = document.body.outerHTML;
        var items = Array.from(root.querySelectorAll('article a')).map(function(link) {
          return { text: link.textContent, url: link.href, card: link.closest('article'), sourceNode: link };
        });
        var parts = homepageLeadContextDescriptions({ root: root, items: items });
        return {
          markdown: sectionedListMarkdownWithDescriptions({
            regions: [{ node: root, label: '', cards: items }]
          }, parts),
          descriptions: parts.map(function(part) { return part.markdown; }),
          unchanged: before === document.body.outerHTML
        };
      };
      })(window);
    JS
  end

  it 'retains independent unlinked informational cards between selected records' do
    html = '<main><article><a href="/one">First record</a></article>' \
           '<section><h2>Perfect For</h2><div class="grid">' \
           '<div><div class="use-case-card"><h3>Desktop Applications</h3>' \
           '<p>Reliable updates for native desktop and cross-platform applications.</p></div></div>' \
           '<div><div class="use-case-card"><h3>Development Teams</h3>' \
           '<p>Automated deployment workflows and version management for teams.</p></div></div>' \
           '</div></section><article><a href="/two">Second record</a></article></main>'
    with_url_page('https://publication.example.test/', html) do |page|
      page.add_script_tag(content: structured_information_probe)
      result = page.evaluate('structuredInformationProbe(document.querySelector("main"))')
      expect(result.fetch('markdown')).to match(
        /First record.*Perfect For.*Desktop Applications.*Reliable updates.*Development Teams.*Automated deployment.*Second record/m
      )
      expect(result.fetch('unchanged')).to be(true)
    end
  end

  it 'does not import interactive, hidden, or selected card material as informational cards' do
    cards = '<div><div class="card"><h3>Alpha audience</h3><p>Published audience explanation for readers.</p></div></div>' \
            '<div><div class="card"><h3>Beta audience</h3><p>Another audience explanation for readers.</p></div></div>'
    cases = [
      cards.sub('class="card"', 'class="card" hidden'),
      cards.sub('class="card"', 'class="card" onclick="void 0"'),
      cards.sub('Published audience', '<a href="/target">Published</a> audience'),
      cards.sub('class="card"', 'class="card" role="button"')
    ]
    with_url_page('https://publication.example.test/', '<main></main>') do |page|
      page.add_script_tag(content: structured_information_probe)
      cases.each do |fragment|
        result = page.evaluate_func(<<~JS, fragment)
          fragment => {
            const root = document.querySelector('main');
            root.innerHTML = '<article><a href="/one">First record</a></article>' +
              '<section><h2>Audiences</h2><div>' + fragment + '</div></section>' +
              '<article><a href="/two">Second record</a></article>';
            return structuredInformationProbe(root);
          }
        JS
        expect(result.fetch('markdown')).not_to include('Alpha audience', 'Beta audience')
        expect(result.fetch('unchanged')).to be(true)
      end
    end
  end

  it 'omits hidden descendants within informational card text' do
    html = '<main><article><a href="/one">First record</a></article>' \
           '<section><h2>Audiences</h2><div>' \
           '<div class="card"><h3>Alpha<span hidden> secret title</span></h3>' \
           '<p>Visible explanation<span hidden> secret explanation</span> for readers.</p></div>' \
           '<div class="card"><h3>Beta</h3><p>Another visible explanation for readers.</p></div>' \
           '</div></section></main>'
    with_url_page('https://publication.example.test/', html) do |page|
      page.add_script_tag(content: structured_information_probe)
      result = page.evaluate('structuredInformationProbe(document.querySelector("main"))')
      expect(result.fetch('markdown')).to include('Alpha', 'Visible explanation', 'Beta')
      expect(result.fetch('markdown')).not_to include('secret title', 'secret explanation')
      expect(result.fetch('unchanged')).to be(true)
    end
  end

  it 'retains adjacent repeated visible text fields in source order without changing the page' do
    html = <<~HTML
      <!doctype html><html><head><title>Public museum latest events</title></head><body><main>
        <h1>Latest public events</h1>
        <p>Discover the current public programme and upcoming events across our galleries.</p>
        <article><h2>First independent exhibition</h2><a href="/one">Information</a></article>
        <div><h2>Visiting times</h2><div>
          <div><div>East gallery</div><div>Open today</div><div>10–18 hours</div></div>
          <div><div>West gallery</div><div>Closed today</div></div>
          <div hidden><div>Hidden gallery</div><div>Hidden status</div></div>
        </div><div><a href="/tickets">Tickets</a></div></div>
        <article><h2>Second independent exhibition</h2><a href="/two">Information</a></article>
        <article><h2>Third independent exhibition</h2><a href="/three">Information</a></article>
        <article><h2>Fourth independent exhibition</h2><a href="/four">Information</a></article>
        <article><h2>Fifth independent exhibition</h2><a href="/five">Information</a></article>
      </main></body></html>
    HTML

    with_url_page('https://museum.example.test/', html) do |page|
      before = page.evaluate('document.body.outerHTML')
      payload = FetchUtil::Extractor.new.extract(page)
      markdown = payload.fetch('markdown')
      ordered = ['First independent exhibition', 'Visiting times', 'East gallery',
                 'Open today', '10–18 hours', 'West gallery', 'Closed today',
                 'Second independent exhibition']
      positions = ordered.map { |value| markdown.index(value) }

      expect(payload.fetch('contentType')).to eq('list')
      expect(positions).not_to include(nil)
      expect(positions).to eq(positions.sort)
      expect(markdown).not_to include('Hidden gallery', 'Hidden status')
      expect(page.evaluate('document.body.outerHTML')).to eq(before)
    end
  end

  it 'preserves the ownership, visibility, disclosure and interface boundaries' do
    rows = '<div><div>Gallery A</div><div>Open</div><div>10–18</div></div>' \
           '<div><div>Gallery B</div><div>Closed</div></div>'
    group = "<div id='group'>#{rows}</div>"
    cases = {
      'valid' => "<div><h2>Visiting times</h2>#{group}</div>",
      'hidden-group' => "<div><h2>Visiting times</h2>#{group.sub("<div id=", "<div hidden id=")}</div>",
      'hidden-heading' => "<div><h2 hidden>Visiting times</h2>#{group}</div>",
      'closed' => "<details><summary>More</summary><div><h2>Visiting times</h2>#{group}</div></details>",
      'navigation' => "<nav><h2>Visiting times</h2>#{group}</nav>",
      'form' => "<form><h2>Visiting times</h2>#{group}</form>",
      'record' => "<article><h2>Visiting times</h2>#{group}<a href='/owned'>Owned record</a></article>",
      'disabled' => "<div aria-disabled='true'><h2>Visiting times</h2>#{group}</div>",
      'inert' => "<div inert><h2>Visiting times</h2>#{group}</div>",
      'role' => "<div><h2>Visiting times</h2>#{group.sub("id='group'", "id='group' role='menu'")}</div>",
      'record-class' => "<div><h2>Visiting times</h2>#{group.sub("id='group'", "id='group' class='card'")}</div>",
      'nested-record-class' => "<div><h2>Visiting times</h2>#{group.sub("<div>Open</div>", '<div class="story">Open</div>')}</div>",
      'handler' => "<div><h2>Visiting times</h2>#{group.sub("<div>Open</div>", '<div onclick="void(0)">Open</div>')}</div>",
      'controlled' => "<div><h2>Visiting times</h2>#{group.sub("id='group'", "id='group' aria-controls='panel'")}</div>",
      'popover' => "<div><h2>Visiting times</h2>#{group.sub("id='group'", "id='group' popover")}</div>",
      'interactive' => "<div><h2>Visiting times</h2>#{group.sub("Open", '<a href="/open">Open</a>')}</div>",
      'ambiguous-heading' => "<div><h2>Visiting times</h2>#{group}<h3>Another heading</h3></div>",
      'malformed' => "<div><h2>Visiting times</h2>#{group.sub("<div>Open</div>", "<div><span>Open</span></div>")}</div>",
      'one-row' => "<div><h2>Visiting times</h2><div><div><div>A</div><div>Open</div></div></div></div>"
    }

    with_url_page('https://museum.example.test/', '<html><body><main></main></body></html>') do |page|
      page.add_script_tag(content: structured_information_probe)
      cases.each do |name, fragment|
        observation = page.evaluate_func(<<~JS, fragment)
          fragment => {
            const root = document.querySelector('main');
            root.innerHTML = '<article><a href="/before">Before record</a></article>' +
              fragment + '<article><a href="/after">After record</a></article>';
            return structuredInformationProbe(root);
          }
        JS
        descriptions = observation.fetch('descriptions').join(' ')

        expect(observation.fetch('unchanged')).to eq(true), name
        if name == 'valid'
          expect(descriptions).to include('Gallery A — Open — 10–18', 'Gallery B — Closed')
          expect(observation.fetch('markdown')).to match(/Before record.*Visiting times.*Gallery A.*Gallery B.*After record/m)
        else
          expect(descriptions).not_to include('Gallery A', 'Gallery B'), name
        end
      end
    end
  end
end
