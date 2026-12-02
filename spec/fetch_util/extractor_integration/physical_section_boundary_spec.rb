# frozen_string_literal: true

require 'spec_helper'
require 'support/extractor_integration_helpers'
require 'nokogiri'

RSpec.describe 'Physical sibling section boundaries' do
  include_context 'extractor integration helpers'

  def physical_section_boundary_source
    root = File.expand_path('../../..', __dir__)
    source = File.readlines(File.join(root, 'websieve/manifest.txt'), chomp: true)
                 .reject { |path| path.empty? || path.start_with?('#') }
                 .map { |path| File.read(File.join(root, 'websieve', path)) }.join("\n")
    ending = '})(window);'
    raise 'unexpected bundle ending' unless source.scan(ending).length == 1

    source.sub(ending, <<~JAVASCRIPT)
      window.physicalSectionBoundaryProbe = function(selected) {
        return withInertDomWork(function() {
          return withComposedDomRead(function() {
            var before = document.body.outerHTML;
            var clone = safeReadableDocumentClone();
            var copies = new Map();
            pruneHiddenClone(document.documentElement, clone.documentElement, null, null, null, copies);
            var image = document.querySelector('#physical-image');
            var imageSnapshot = readerPhysicalSectionSnapshot(image, copies);
            var owner = selected ? document.querySelector('main') : null;
            var context = prepareReaderPhysicalSections(clone, copies, owner);
            var attribute = context && context.attribute;
            function marked(id) {
              var copy = copies.get(document.getElementById(id));
              return !!(copy && attribute && copy.hasAttribute(attribute));
            }
            return {
              unchanged: before === document.body.outerHTML,
              attribute: attribute,
              imageSnapshot: imageSnapshot,
              marked: {
                intro: marked('physical-intro'),
                ordinaryAria: marked('physical-aria'),
                image: marked('physical-image'),
                inactive: marked('physical-inactive'),
                inert: marked('physical-inert'),
                finish: marked('physical-finish')
              }
            };
          })({});
        })({});
      };
      window.physicalSectionRestoreProbe = function(content, snapshots, text) {
        var before = document.body.outerHTML;
        var article = restoreReaderPhysicalSections(
          {content: content, textContent: text},
          {attribute: 'data-private-section', snapshots: snapshots}
        );
        return {
          html: article.content,
          text: article.textContent,
          visibleText: plainTextWithoutClosedDisclosures(article.content, article.textContent),
          sourceOwned: article.sourceOwnedPhysicalSections === true,
          unchanged: before === document.body.outerHTML
        };
      };
      window.physicalHeadingRestoreProbe = function(content) {
        var source = document.createElement('h1');
        source.textContent = 'Source heading';
        var context = {
          attribute: 'data-private-section',
          snapshots: ['<section>First</section>', '<section>Last</section>'],
          headingAttribute: 'data-private-heading',
          headingSignatures: [{section: 0, signature: readabilityHeadingRoleSignature(source)}]
        };
        return restoreReaderPhysicalSections({content: content}, context).content;
      };
      })(window);
    JAVASCRIPT
  end

  def physical_section_boundary_document
    <<~HTML
      <html><head><title>Community resource portal</title></head><body><main>
        <section id="physical-intro" data-fetchutil-reader-physical-section="authored-section">
          <h1>Community resource portal</h1>
          <p>Local residents can explore public records and shared community resources.</p>
        </section>
        <section id="physical-aria" aria-hidden="true"><h2>Visually present resources</h2>
          <p>This ordinary section is visibly rendered despite its accessibility attribute.</p>
          <a href="/resources">Explore community resources</a></section>
        <section id="physical-image"><img src="/map.png" alt="Community resource map"></section>
        <section id="physical-inactive" class="slick-slide" aria-hidden="true">
          <h2>Inactive slider</h2><a href="/inactive">Inactive item</a></section>
        <section id="physical-inert" inert><h2>Inert section</h2><a href="/inert">Inert item</a></section>
        <section id="physical-finish"><h2>About this portal</h2>
          <p>Additional information explains where community records come from.</p></section>
      </main></body></html>
    HTML
  end

  it 'retains source heading roles and card destinations across physical sections' do
    sections = (1..4).map do |number|
      <<~HTML
        <section><h1>Resource collection #{number}</h1>
          <p>Explore the materials and descriptions provided in collection #{number}.</p>
          <div class="cards">
            <div class="card"><h2><a href="/resource/#{number}">Resource #{number}</a></h2>
              <p>Detailed information about this public resource.</p></div>
          </div>
        </section>
      HTML
    end.join
    html = "<html><head><title>Community resources</title></head><body><main>#{sections}</main></body></html>"
    with_url_page('https://portal.example.test/', html) do |page|
      before = page.evaluate('document.body.outerHTML')
      payload = FetchUtil::Extractor.new(reader_mode: true).extract(page)
      headings = Nokogiri::HTML5.fragment(payload.fetch('html')).css('h1').map(&:text)
      (1..4).each do |number|
        expect(headings).to include("Resource collection #{number}")
        expect(payload.fetch('html')).to include("Resource collection #{number}", "/resource/#{number}")
        expect(payload.fetch('markdown')).to include("Resource collection #{number}", "/resource/#{number}")
      end
      expect(payload.fetch('html')).not_to include('data-fetchutil-reader-physical-heading')
      expect(page.evaluate('document.body.outerHTML')).to eq(before)
    end
  end

  it 'restores only uniquely witnessed unchanged physical heading roles' do
    with_page('<html><body><main>Unchanged document</main></body></html>') do |page|
      page.add_script_tag(content: physical_section_boundary_source)
      start = '<div><section data-private-section="0">'
      finish = '</section><section data-private-section="1">Last</section></div>'
      cases = {
        '<h2 data-private-heading="0">Source heading</h2>' => 'h1',
        '<h2 data-private-heading="0">Changed heading</h2>' => 'h2',
        '<h2 data-private-heading="00">Source heading</h2>' => 'h2',
        '<h2 data-private-heading="0">Source heading</h2><h2 data-private-heading="0">Source heading</h2>' => 'h2'
      }
      cases.each do |heading, expected|
        output = Nokogiri::HTML5.fragment(page.evaluate('physicalHeadingRestoreProbe(arguments[0])',
                                                        "#{start}#{heading}#{finish}"))
        expect(output.at_css('section').element_children.first.name).to eq(expected)
        expect(output.css('[data-private-heading]')).to be_empty
      end
      moved = '<div><section data-private-section="0">First</section>' \
              '<section data-private-section="1"><h2 data-private-heading="0">Source heading</h2></section></div>'
      output = Nokogiri::HTML5.fragment(page.evaluate('physicalHeadingRestoreProbe(arguments[0])', moved))
      expect(output.at_css('h2').text).to eq('Source heading')
      expect(output.css('[data-private-heading]')).to be_empty
      malformed = '<div><section data-private-section="1">' \
                  '<h2 data-private-heading="0">Source heading</h2></section>' \
                  '<section data-private-section="0">First</section></div>'
      output = Nokogiri::HTML5.fragment(page.evaluate('physicalHeadingRestoreProbe(arguments[0])', malformed))
      expect(output.at_css('h2').text).to eq('Source heading')
      expect(output.css('[data-private-heading]')).to be_empty
    end
  end

  it 'preserves visible sections, image-only sections and authored markers without treating inactive panels as material' do
    with_url_page('https://portal.example.test/en/', physical_section_boundary_document) do |page|
      page.add_script_tag(content: physical_section_boundary_source)
      result = page.evaluate('physicalSectionBoundaryProbe(false)')
      expect(result.fetch('unchanged')).to be(true)
      expect(result.fetch('attribute')).to eq('data-fetchutil-reader-physical-section-owned')
      expect(result.fetch('marked')).to eq(
        'intro' => true, 'ordinaryAria' => true, 'image' => true,
        'inactive' => false, 'inert' => false, 'finish' => true
      )
      snapshot = Nokogiri::HTML5.fragment(result.fetch('imageSnapshot'))
      expect(snapshot.at_css('img[alt="Community resource map"]')['src'])
        .to eq('https://portal.example.test/map.png')

      selected = page.evaluate('physicalSectionBoundaryProbe(true)')
      expect(selected.fetch('unchanged')).to be(true)
      expect(selected.fetch('attribute')).to be_nil
      expect(selected.fetch('marked').values).to all(be(false))
    end
  end

  it 'rejects ambiguous restoration witnesses and does not mark absent null snapshots as restored' do
    snapshots = ['<section>First</section>', '<section id="restored">Middle</section>', '<section>Last</section>']
    marker = 'data-private-section'
    witnesses = [
      "<div><section #{marker}='2'>Last</section><section #{marker}='0'>First</section></div>",
      "<div><section #{marker}='0'>First</section><section #{marker}='0'>Duplicate</section></div>",
      "<div><section #{marker}='0'>First</section><div><section #{marker}='2'>Last</section></div></div>",
      "<div><section #{marker}='0'>First</section></div>",
      "<div><section #{marker}='0'>First</section><section #{marker}='02'>Last</section></div>",
      "<div><section #{marker}='0'>First</section><section #{marker}='3'>Out of range</section></div>"
    ]

    with_page('<html><body><main>Unchanged document</main></body></html>') do |page|
      page.add_script_tag(content: physical_section_boundary_source)
      witnesses.each do |html|
        result = page.evaluate('physicalSectionRestoreProbe(arguments[0], arguments[1])', html, snapshots)
        output = Nokogiri::HTML5.fragment(result.fetch('html'))
        expect(result.fetch('unchanged')).to be(true)
        expect(result.fetch('sourceOwned')).to be(false), "unexpected restoration for #{html}"
        expect(output.at_css('#restored')).to be_nil
        expect(output.css("[#{marker}]")).to be_empty
      end
      html = '<div><section data-private-section="0">First</section>' \
             '<section data-private-section="2">Last</section></div>'
      result = page.evaluate('physicalSectionRestoreProbe(arguments[0], arguments[1])', html,
                             ['<section>First</section>', nil, '<section>Last</section>'])
      expect(result).to include('sourceOwned' => false, 'unchanged' => true)
      expect(result.fetch('html')).to eq('<div><section>First</section><section>Last</section></div>')
    end
  end

  it 'keeps original reader text when no physical section is inserted' do
    first_and_last = '<div><section data-private-section="0">First</section>' \
                     '<section data-private-section="2">Last</section></div>'
    complete = '<div><section data-private-section="0">First</section>' \
               '<section data-private-section="1">Last</section></div>'
    first = '<section>First</section>'
    last = '<section>Last</section>'
    middle = '<section>Middle</section>'
    original_text = "First\n\nLast"

    with_page('<html><body><main>Unchanged document</main></body></html>') do |page|
      page.add_script_tag(content: physical_section_boundary_source)
      [[complete, [first, last]], [first_and_last, [first, nil, last]]].each do |content, snapshots|
        result = page.evaluate('physicalSectionRestoreProbe(arguments[0], arguments[1], arguments[2])',
                               content, snapshots, original_text)
        expect(result).to include('text' => original_text, 'sourceOwned' => false, 'unchanged' => true)
      end
      result = page.evaluate('physicalSectionRestoreProbe(arguments[0], arguments[1], arguments[2])',
                             first_and_last, [first, middle, last], original_text)
      expect(result).to include('text' => 'First Middle Last', 'sourceOwned' => true, 'unchanged' => true)
    end
  end

  it 'separates inserted block sections without changing native HTML or disclosure visibility' do
    first = '<section data-private-section="0">Introductory section</section>'
    last = '<section data-private-section="2">Final resources</section>'
    disclosure = '<section id="restored"><details><summary>Public guide</summary>' \
                 '<p>Closed answer</p></details></section>'
    snapshots = ['<section>Introductory section</section>', disclosure, '<section>Final resources</section>']

    with_page('<html><body><main>Unchanged document</main></body></html>') do |page|
      page.add_script_tag(content: physical_section_boundary_source)
      result = page.evaluate('physicalSectionRestoreProbe(arguments[0], arguments[1], arguments[2])',
                             "<div>#{first}\n\n#{last}</div>", snapshots,
                             "Introductory section\n\nFinal resources")
      expect(result).to include('text' => 'Introductory section Public guideClosed answer Final resources',
                                'visibleText' => 'Introductory section Public guide Final resources',
                                'sourceOwned' => true, 'unchanged' => true)
      expect(result.fetch('html')).to eq(
        "<div><section>Introductory section</section>\n\n #{disclosure} <section>Final resources</section></div>"
      )
    end
  end

  it 'restores distinct equal destinations in physical sibling order' do
    snapshots = [
      '<section>First</section>',
      '<section id="one"><a href="https://portal.example.test/shared">First resource</a></section>',
      '<section id="two"><a href="https://portal.example.test/shared">Second resource</a></section>',
      '<section>Last</section>'
    ]
    html = '<div><section data-private-section="0">First</section>' \
           '<section data-private-section="3">Last</section></div>'

    with_page('<html><body><main>Unchanged document</main></body></html>') do |page|
      page.add_script_tag(content: physical_section_boundary_source)
      result = page.evaluate('physicalSectionRestoreProbe(arguments[0], arguments[1])', html, snapshots)
      output = Nokogiri::HTML5.fragment(result.fetch('html'))
      expect(result).to include('sourceOwned' => true, 'unchanged' => true)
      expect(output.css('div > section').map { |node| node['id'] || node.text }).to eq(%w[First one two Last])
      expect(output.css('a[href="https://portal.example.test/shared"]').map(&:text))
        .to eq(['First resource', 'Second resource'])
      expect(output.css('[data-private-section]')).to be_empty
    end
  end
end
