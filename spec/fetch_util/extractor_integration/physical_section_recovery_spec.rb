# frozen_string_literal: true

require 'spec_helper'
require 'support/extractor_integration_helpers'
require 'nokogiri'
require 'uri'

RSpec.describe 'Physical sibling section recovery' do
  include_context 'extractor integration helpers'

  def section_recovery_document
    <<~HTML
      <html><head><title>Community data portal | Example</title></head>
      <body><header><a href="/menu">Excluded site navigation</a></header>
      <main id="portal">
        <section><h1>Community data portal</h1>
          <p>Explore public data, discover community resources, and learn how local services work.</p>
        </section>
        <section class="resource-panel" data-fetchutil-reader-physical-section="authored-section">
          <div><h2>Selected resources</h2>
            <div class="resource-footer"><a href="/all">All resources</a></div>
            <div class="resource-grid">
              <a href="/records/shared?view=full#details"><h3>First community resource</h3>
                <p>The first independently authored record describes useful public information.</p>
              </a>
              <a href="/records/shared?view=full#details"><h3>Second community resource</h3>
                <p>The second independently authored record retains the same destination separately.</p>
              </a>
              <a href="/records/third"><h3>Third community resource</h3>
                <p>The third independently authored record describes a different public resource.</p>
              </a>
            </div>
            <section><h2>Reuse statistics</h2><div>
              <div><strong>792 141</strong><span>Total visits</span></div>
              <div><strong>25 864</strong><span>Total downloads</span></div>
              <a href="/all"><strong>7</strong><span>Applications</span></a>
              <div aria-hidden="true">Excluded hidden range</div>
            </div><a href="/stats">View statistics</a></section>
          </div>
        </section>
        <section><h2>Our community mission</h2>
          <p>The community explains its shared mission and publishes detailed information for local residents.</p>
          <p>Its public resources support transparency, education, research, and responsible reuse.</p>
        </section>
        <section><h2>Public guidance</h2>
          <p>Guidance describes how people can interpret public information and ask further questions.</p>
          <a href="/guide">Read the complete public guide</a>
        </section>
        <section hidden><h2>Excluded hidden section</h2><p>Hidden sibling content is not public.</p></section>
        <section class="related"><h2>Related stories</h2><a href="/related">Excluded related link</a></section>
      </main>
      <nav><a href="/account">Excluded account navigation</a></nav></body></html>
    HTML
  end

  def normalized_text(node)
    node.text.gsub(/\s+/, ' ').strip
  end

  def ordered_element_material(root, selector)
    root.css(selector).map { |node| [node.name, normalized_text(node)] }.reject { |_, text| text.empty? }
  end

  def expect_ordered_subsequence(actual, expected)
    cursor = 0
    actual.each { |item| cursor += 1 if expected[cursor] == item }
    expect(cursor).to eq(expected.length)
  end

  it 'preserves an ordinary list when no reader-owned sibling restoration occurs' do
    with_url_page('https://portal.example.test/en/', section_recovery_document) do |page|
      before = page.evaluate('document.body.outerHTML')
      payload = extract(page)
      result = Nokogiri::HTML5.fragment(payload.fetch('html'))

      expect(page.evaluate('document.body.outerHTML')).to eq(before)
      expect(payload.fetch('contentType')).to eq('list')
      expect(payload.fetch('readerMode')).to be(false)
      expect(payload.fetch('warnings')).to be_empty
      expect(result.css('h1, h2, h3').map { |node| normalized_text(node) }).to eq(
        ['Community data portal', 'Selected resources', 'First community resource',
         'Second community resource', 'Third community resource', 'Reuse statistics',
         'Our community mission', 'Public guidance', 'Related stories']
      )
      expect(result.css('a[href]').map { |node| node['href'] }).to eq(
        ['https://portal.example.test/records/shared?view=full#details',
         'https://portal.example.test/records/shared?view=full#details',
         'https://portal.example.test/records/third',
         'https://portal.example.test/all',
         'https://portal.example.test/stats',
         'https://portal.example.test/guide',
         'https://portal.example.test/related']
      )
      expect(result.at_css('[data-fetchutil-reader-physical-section]')['data-fetchutil-reader-physical-section']).to eq('authored-section')
      expect(payload.fetch('markdown')).to include('First community resource', 'Second community resource')
    end
  end

  it 'does not restore a sibling collection outside an independently owned article' do
    article = <<~HTML
      <html><head><title>Independent report</title></head><body><main>
        <section><article><h1>Independent report</h1>
          <p>Researchers describe the evidence for an independently authored report and its findings in detail.</p>
          <p>The report explains its methods, limitations, and implications for the wider community.</p>
        </article></section>
        <section class="related"><h2>Related stories</h2>
          <a href="/related"><h3>Excluded independent recommendation</h3></a></section>
        <section><nav><a href="/menu">Excluded navigation</a></nav></section>
      </main></body></html>
    HTML
    with_url_page('https://portal.example.test/report', article) do |page|
      before = page.evaluate('document.body.outerHTML')
      payload = extract(page)
      expect(page.evaluate('document.body.outerHTML')).to eq(before)
      expect(payload.fetch('contentType')).to eq('article')
      expect(payload.fetch('readerMode')).to be(true)
      expect(payload.fetch('warnings')).to be_empty
      expect(payload.fetch('markdown')).to include('Researchers describe the evidence')
      expect(payload.fetch('markdown')).not_to include('Excluded independent recommendation')
      expect(payload.fetch('markdown')).to include('Excluded navigation')
    end
  end

  it 'retains source-derived portal sections and distinct same-destination links' do
    url = 'https://data.gov.gr/en/'
    fixture = File.expand_path('../../fixtures/physical_portal_sections_derived.html', __dir__)
    source = Nokogiri::HTML5.parse(File.read(fixture))

    with_url_page(url, File.read(fixture)) do |page|
      page.command('Emulation.setDeviceMetricsOverride', width: 1366, height: 900, deviceScaleFactor: 1, mobile: false)
      before = page.evaluate('document.body.outerHTML')
      payload = extract(page)
      result = Nokogiri::HTML5.fragment(payload.fetch('html'))
      expect(page.evaluate('document.body.outerHTML')).to eq(before)
      expect(payload.fetch('contentType')).to eq('article')
      expect(payload.fetch('readerMode')).to be(true)
      expect(payload.fetch('warnings')).to be_empty

      # The saved parent list retained every heading and paragraph in this
      # sanitized main, so use the fixture itself as an occurrence-aware oracle.
      headings = 'h1, h2, h3, h4, h5, h6'
      source_main = source.at_css('main')
      expect(ordered_element_material(source_main, headings).length).to eq(15)
      expect(ordered_element_material(source_main, 'p').length).to eq(20)
      expect_ordered_subsequence(ordered_element_material(result, headings), ordered_element_material(source_main, headings))
      expect_ordered_subsequence(ordered_element_material(result, 'p'), ordered_element_material(source_main, 'p'))

      %w[.proposal-key-stats section.proposal-snapshot].each do |selector|
        original = source.at_css(selector)
        restored = result.at_css(selector)
        expect(restored).not_to be_nil
        expect(normalized_text(restored)).to eq(normalized_text(original))
        expect(restored.css('h2, h3').map { |node| [node.name, normalized_text(node)] })
          .to eq(original.css('h2, h3').map { |node| [node.name, normalized_text(node)] })
        expected_links = original.css('a[href]').map { |node| [URI.join(url, node['href']).to_s, normalized_text(node)] }
        actual_links = restored.css('a[href]').map { |node| [node['href'], normalized_text(node)] }
        expect(actual_links).to eq(expected_links)
      end

      source_destinations = source.css('main a[href]').map { |node| URI.join(url, node['href']).to_s }.tally
      actual_destinations = result.css('a[href]').map { |node| node['href'] }.tally
      source_destinations.each do |destination, count|
        expect(actual_destinations.fetch(destination, 0)).to be >= count
      end
      categories = result.css('a[href]').select { |node| node['href'].include?('/dataset?q=theme:') }
      expect(categories.length).to eq(13)
      shared = result.css('a[href="https://data.gov.gr/en/showcase"]').map { |node| normalized_text(node) }
      expect(shared.length).to eq(2)
      expect(shared.first).to eq('All Applications')
      expect(shared.last).to start_with('7 Applications')
      expect(payload.fetch('markdown')).to include('All Applications', 'Reuse Statistics', 'Total Visits', 'Total Downloads')
      expect(payload.fetch('markdown')).to include('href="https://data.gov.gr/en/showcase"')
      expect(result.css('[data-fetchutil-reader-physical-section]')).to be_empty
    end
  end
end
