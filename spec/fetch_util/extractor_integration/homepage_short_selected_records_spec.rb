# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Homepage short selected records' do
  include_context 'extractor integration helpers'

  def short_selected_record_probe
    root = ENV.fetch('FETCH_UTIL_BOUND_SOURCE_ROOT') { File.expand_path('../../..', __dir__) }
    directory = File.join(root, 'websieve')
    source = File.readlines(File.join(directory, 'manifest.txt'), chomp: true)
                 .reject { |name| name.empty? || name.start_with?('#') }
                 .map { |name| File.read(File.join(directory, name)) }.join("\n")
    raise 'private closure changed' unless source.scan('})(window);').length == 1

    source.sub('})(window);', <<~JS)
      window.shortSelectedRecordProbe = function(mode) {
        var before = document.body.outerHTML;
        var root = document.body;
        var clones = new Map();
        var cleaned = visibleListClone(root, null, clones, true);
        var leadItems = Array.from(root.querySelectorAll('[data-lead]')).map(function(link) {
          return { text: link.textContent, url: link.href, sourceNode: link, card: link.parentElement };
        });
        var selected = Array.from(root.querySelectorAll('[data-short]')).map(function(link) {
          var copied = clones.get(link);
          var card = clones.get(link.parentElement);
          return { text: link.textContent, url: link.href, sourceNode: copied, card: card,
            detail: copied && card ? homepageLeadShortRecordText(card, copied) : '' };
        });
        if (mode === 'clone-detail' && selected[0]) selected[0].detail = 'Injected detail';
        if (mode === 'clone-title' && selected[0]) selected[0].text = 'Injected';
        if (mode === 'missing-map' && selected[0]) clones.delete(root.querySelector('[data-short]'));
        if (mode === 'outside-source') root = document.querySelector('#outside');
        var result = homepageLeadWithSelectedShortRecords({ root: document.body, items: leadItems }, {
          listExtraction: { sourceNode: root, root: cleaned, items: selected, sourceClones: clones }
        });
        var descriptions = [{ node: document.querySelector('h2'), markdown: '## Collection' }];
        return {
          texts: result.items.map(function(item) { return item.text; }),
          markdown: sectionedListMarkdownWithDescriptions({
            regions: [{ node: document.body, label: '', cards: result.items }]
          }, descriptions),
          unchanged: before === document.body.outerHTML
        };
      };
      })(window);
    JS
  end

  it 'retains every independently selected short record and its detail in physical order' do
    html = <<~HTML
      <html><body><main><h2>Collection</h2>
        <article><a data-lead href="/first">First selected exhibition</a></article>
        <div><a data-short href="/hours">Today</a>Open from 10 to 18</div>
        <article><a data-lead href="/second">Second selected exhibition</a></article>
        <div><a data-short href="/visit">Visit</a>Free admission this evening</div>
        <article><a data-lead href="/third">Third selected exhibition</a></article>
      </main></body></html>
    HTML
    with_url_page('https://museum.example.test/', html) do |page|
      page.add_script_tag(content: short_selected_record_probe)
      result = page.evaluate("shortSelectedRecordProbe('valid')")
      expect(result.fetch('texts')).to eq(
        ['First selected exhibition', 'Today', 'Second selected exhibition', 'Visit', 'Third selected exhibition']
      )
      expect(result.fetch('markdown')).to match(
        /First selected exhibition.*Today.*Open from 10 to 18.*Second selected exhibition.*Visit.*Free admission this evening.*Third selected exhibition/m
      )
      expect(result.fetch('unchanged')).to eq(true)
    end
  end

  it 'fails closed on unavailable, ambiguous, unsafe or uncorroborated records' do
    valid = '<div><a data-short href="/hours">Today</a>Open from 10 to 18</div>'
    cases = {
      'hidden' => valid.sub('<div>', '<div hidden>'),
      'closed' => "<details><summary>More</summary>#{valid}</details>",
      'navigation' => "<nav>#{valid}</nav>",
      'toolbar' => "<div role='toolbar'>#{valid}</div>",
      'inert' => valid.sub('<div>', '<div inert>'),
      'disabled' => valid.sub('<div>', '<div aria-disabled="true">'),
      'button role' => valid.sub('<a ', '<a role="button" '),
      'unsafe destination' => valid.sub('/hours', 'javascript:void(0)'),
      'account destination' => valid.sub('/hours', '/account'),
      'second link' => valid.sub('</div>', '<a href="/other">Other</a></div>'),
      'nested content' => valid.sub('Open from 10 to 18', '<span>Open from 10 to 18</span>'),
      'preceding detail' => '<div>Before<a data-short href="/hours">Today</a>Open from 10 to 18</div>',
      'missing detail' => valid.sub('Open from 10 to 18', ''),
      'existing destination' => valid.sub('/hours', '/first'),
      'duplicate destination' => valid + valid,
      'clone-detail' => valid,
      'clone-title' => valid,
      'missing-map' => valid,
      'outside-source' => valid
    }
    base = '<html><body><main><h2>Collection</h2><article>' \
           '<a data-lead href="/first">First selected exhibition</a></article>CONTENT' \
           '<article><a data-lead href="/second">Second selected exhibition</a></article>' \
           '</main><div id="outside"></div></body></html>'
    with_url_page('https://museum.example.test/', base.sub('CONTENT', '')) do |page|
      page.add_script_tag(content: short_selected_record_probe)
      cases.each do |name, fragment|
        result = page.evaluate_func(<<~JS, [base.sub('CONTENT', fragment), name])
          args => {
            document.body.innerHTML = new DOMParser().parseFromString(args[0], 'text/html').body.innerHTML;
            return shortSelectedRecordProbe(args[1]);
          }
        JS
        expect(result.fetch('texts')).to eq(['First selected exhibition', 'Second selected exhibition']), name
        expect(result.fetch('unchanged')).to eq(true), name
      end
    end
  end

  it 'retains the selected short record through ordinary homepage extraction' do
    cards = 5.times.map do |index|
      "<article><a href='/exhibition-#{index}'>Independent exhibition number #{index}</a></article>"
    end
    html = <<~HTML
      <!doctype html><html><head><title>Latest museum exhibitions</title></head><body><main><article>
        <h1>Latest museum exhibitions</h1>
        <p>Discover the current public programme throughout our museum and galleries.</p>
        #{cards.first}<div><a href="/hours">Today only!</a>Open from 10 to 18</div>#{cards.drop(1).join}
      </article></main></body></html>
    HTML
    with_url_page('https://museum.example.test/', html) do |page|
      before = page.evaluate('document.body.outerHTML')
      page.add_script_tag(content: short_selected_record_probe.sub('window.shortSelectedRecordProbe = function(mode) {', <<~JS))
        window.shortSelectedListProbe = function() {
          var content = listContent(collectMetadata(), { portalRoot: true });
          return content.listExtraction.items.map(function(item) {
            return { text: item.text, detail: item.detail };
          });
        };
        window.shortSelectedRecordProbe = function(mode) {
      JS
      expect(page.evaluate('shortSelectedListProbe()')).to include(
        'text' => 'Today only!', 'detail' => 'Open from 10 to 18'
      )
      payload = FetchUtil::Extractor.new.extract(page)
      expect(payload.fetch('markdown')).to match(
        /Independent exhibition number 0.*Today only!.*Open from 10 to 18.*Independent exhibition number 1/m
      )
      expect(page.evaluate('document.body.outerHTML')).to eq(before)
    end
  end
end
