# frozen_string_literal: true

require 'spec_helper'
require 'support/extractor_integration_helpers'
require 'nokogiri'
require 'open3'

RSpec.describe 'Plain Readability linked heading metadata' do
  include_context 'extractor integration helpers'

  def with_linked_heading_article(material)
    introduction = 'The field archive explains the complete observations collected across independent monitoring sites. ' \
                   'The published narrative describes the equipment, sampling dates and the uncertainty of each record. ' \
                   'Readers can follow each field report while distinguishing evidence from material that remains closed.'
    conclusion = 'The interpretation distinguishes observed changes from differences in measurement practice. ' \
                 'Independent comparisons remain available alongside their original limitations and complete provenance. ' \
                 'The archive does not replace the underlying evidence with an inferred or abbreviated answer.'
    html = <<~HTML
      <!doctype html><html><head><title>Field archive reports</title>
      <style>.screen-reader-copy { display: none }</style></head><body>
      <main><article><h1>Field archive reports</h1><p>#{introduction}</p>
      <section><h2>Field reports</h2>#{material}</section>
      <section><h2>Interpretation</h2><p>#{conclusion}</p></section>
      </article></main></body></html>
    HTML
    with_url_page('https://archive.example.test/field-reports/', html) do |page|
      before = page.evaluate('document.body.outerHTML')
      payload = extract_payload(page, reader_mode: true)
      parser = "import sys\nfrom markdown_it import MarkdownIt\nprint(MarkdownIt('commonmark').enable('table').render(sys.stdin.read()))"
      parsed, error, status = Open3.capture3('python3', '-c', parser, stdin_data: payload.fetch('markdown'))
      raise "independent Markdown parser failed: #{error}" unless status.success?

      native = Nokogiri::HTML5.fragment(payload.fetch('html'))
      markdown = Nokogiri::HTML5.fragment(parsed)
      expect(payload.fetch('readerMode')).to be(true)
      [native, markdown].each do |document|
        expect(document.css('p').map { |node| node.text.gsub(/\s+/, ' ').strip }).to include(introduction, conclusion)
      end
      yield native, markdown, payload
    ensure
      expect(page.evaluate('document.body.outerHTML')).to eq(before)
    end
  end

  def linked_heading_record(title, metadata, destination: '/records/shared')
    <<~HTML
      <div class="field-record">
        <h3><a href="#{destination}">#{title}</a></h3>
        <div class="record-metadata">
          <div class="screen-reader-copy">#{metadata}</div>
          <span aria-hidden="true">#{metadata}</span>
        </div>
      </div>
    HTML
  end

  it 'retains each physical linked heading and its own visible metadata in order' do
    first = linked_heading_record('Northern field report', 'Record 1 • 10 observations')
    second = linked_heading_record('Southern field report', 'Record 2 • 11 observations')
    material = <<~HTML
      #{first}
      <details><summary>Closed supporting notes</summary><p>Closed report evidence must not be exposed.</p></details>
      #{second}
    HTML
    with_linked_heading_article(material) do |native, markdown, _payload|
      [native, markdown].each do |document|
        links = document.css('h3 > a[href]')
        expect(links.map(&:text)).to eq(['Northern field report', 'Southern field report'])
        expect(links.map { |link| link['href'] }).to eq(
          ['https://archive.example.test/records/shared', 'https://archive.example.test/records/shared']
        )
        text = document.text.gsub(/\s+/, ' ')
        sequence = ['Northern field report', 'Record 1 • 10 observations', 'Southern field report', 'Record 2 • 11 observations']
        positions = sequence.map { |item| text.index(item) }
        expect(positions).to all(be_a(Integer))
        expect(positions).to eq(positions.sort)
        sequence.each { |item| expect(text.scan(item).length).to eq(1) }
      end
      closed = native.at_css('details:not([open])')
      expect(closed.text).to include('Closed report evidence must not be exposed.') if closed
      expect(markdown.text).not_to include('Closed report evidence must not be exposed.')
    end
  end

  it 'retains visible metadata when a sibling contains a pruned hidden descendant' do
    material = <<~HTML
      <div class="record-wrapper"><div class="image-and-record">
        <div><img src="/records/third.jpg" alt="Field equipment"></div>
        <div class="field-record">
          <h3><a href="/records/third">Eastern field report</a></h3>
          <div class="record-metadata">
            <div>Record 3, <span class="screen-reader-copy">Hidden annotation</span><span>12 observations</span></div>
            <span aria-hidden="true"><span>Record 3</span><span aria-hidden="true"> • </span><span>12 observations</span></span>
          </div>
        </div>
      </div></div>
    HTML
    with_linked_heading_article(material) do |native, markdown, _payload|
      [native, markdown].each do |document|
        expect(document.css('h3 > a').map(&:text)).to eq(['Eastern field report'])
        text = document.text.gsub(/\s+/, ' ')
        expect(text).to include('Record 3, 12 observations', 'Record 3 • 12 observations'), text.inspect
        expect(text).not_to include('Hidden annotation')
      end
    end
  end

  it 'retains neighbouring prose and each record in a shared nested wrapper' do
    records = [
      ['Northern field report', 'Record 1 • 10 observations'],
      ['Southern field report', 'Record 2 • 11 observations'],
      ['Eastern field report', 'Record 3 • 12 observations']
    ]
    records_markup = records.map do |title, metadata|
      <<~HTML
        <div class="accordion-item"><div><div><div><div>
          <div class="image-and-record">
            <div><img src="/records/equipment.jpg" alt="Field equipment"></div>
            #{linked_heading_record(title, metadata)}
          </div>
          <button type="button">Record details</button>
        </div></div></div></div></div>
      HTML
    end.join
    adjacent = 'The archive preserves the complete original report alongside its supporting public evidence.'
    material = <<~HTML
      <div class="content-container" role="presentation">
        <div class="record-group">#{records_markup}</div>
        <div><div><div><h3>Access the original archive</h3><p>#{adjacent}</p></div></div></div>
      </div>
    HTML
    with_linked_heading_article(material) do |native, markdown, _payload|
      [native, markdown].each do |document|
        links = document.css('h3 > a[href]')
        expect(links.map(&:text)).to eq(records.map(&:first))
        text = document.text.gsub(/\s+/, ' ')
        sequence = records.flat_map { |title, metadata| [title, metadata] } +
                   ['Access the original archive', adjacent]
        positions = sequence.map { |item| text.index(item) }
        expect(positions).to all(be_a(Integer))
        expect(positions).to eq(positions.sort)
        sequence.each { |item| expect(text.scan(item).length).to eq(1) }
      end
    end
  end

  it 'does not expose unrelated hidden or closed material through a shared wrapper' do
    material = <<~HTML
      <div class="content-container" role="presentation">
        <div class="record-group">
          #{linked_heading_record("Published field report", "Record A • 8 observations")}
        </div>
        <div role="navigation"><p>Navigation-only recovery sentinel.</p></div>
        <div hidden><p>Hidden recovery sentinel.</p></div>
        <div inert><p>Inert recovery sentinel.</p></div>
        <div aria-hidden="true"><p>Accessibility-hidden recovery sentinel.</p></div>
        <details><summary>Closed notes</summary><p>Closed recovery sentinel.</p></details>
      </div>
    HTML
    with_linked_heading_article(material) do |native, markdown, _payload|
      [native, markdown].each do |document|
        expect(document.text).not_to include(
          'Navigation-only recovery sentinel.', 'Hidden recovery sentinel.',
          'Accessibility-hidden recovery sentinel.'
        )
      end
      closed = native.at_css('details:not([open])')
      expect(closed.text).to include('Closed recovery sentinel.') if closed
      expect(markdown.text).not_to include('Closed recovery sentinel.')
    end
  end

  it 'does not turn navigation, hidden, unsafe or closed records into article content' do
    material = <<~HTML
      #{linked_heading_record("Published field report", "Record A • 8 observations")}
      <nav>#{linked_heading_record("Navigation report", "Navigation metadata")}</nav>
      <div hidden>#{linked_heading_record("Hidden report", "Hidden metadata")}</div>
      <div style="display:none">#{linked_heading_record("CSS hidden report", "CSS hidden metadata")}</div>
      <details><summary>Closed group</summary>#{linked_heading_record("Closed report", "Closed metadata")}</details>
      #{linked_heading_record("Unsafe report", "Unsafe metadata", destination: "javascript:alert(1)")}
    HTML
    with_linked_heading_article(material) do |native, markdown, _payload|
      [native, markdown].each do |document|
        expect(document.text).not_to include(
          'Navigation report', 'Navigation metadata', 'Hidden report', 'Hidden metadata',
          'CSS hidden report', 'CSS hidden metadata', 'Closed report', 'Closed metadata', 'Unsafe metadata'
        )
        expect(document.css('a[href^="javascript:"]')).to be_empty
      end
    end
  end
end
