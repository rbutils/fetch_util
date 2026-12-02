# frozen_string_literal: true

require 'spec_helper'
require 'nokogiri'

RSpec.describe 'Selected table lead headings' do
  include_context 'extractor integration helpers'

  let(:lead) do
    'This independent catalogue explains the available measurements and describes how each observation is collected.'
  end

  def table
    rows = (1..18).map { |index| "<tr><td>Observation #{index}</td><td>Measured value #{index}</td></tr>" }.join
    "<table><tr><th>Observation</th><th>Value</th></tr>#{rows}</table>"
  end

  def document(content)
    "<html><head><title>Independent catalogue</title></head><body><main>#{content}</main></body></html>"
  end

  def reader(page)
    inject_standalone_extractor(page)
    root = File.expand_path('../../..', __dir__)
    paths = File.readlines(File.join(root, 'websieve/manifest.txt'), chomp: true).reject do |line|
      line.empty? || line.start_with?('#')
    end
    source = paths.map { |path| File.read(File.join(root, 'websieve', path)) }.join("\n")
    outro = File.read(File.join(root, 'websieve/99_outro.js'))
    reader_hook = 'window.__tableLeadReader = function() { return JSON.stringify(readabilityContent({})); };'
    reader_hook += <<~JS
      window.__tableLeadRestore = function(html) {
        return restoreReadabilityTableLeadHeadings(html, {
          attribute: 'data-test-table-lead',
          entries: [{ heading: '<h3>Owned heading</h3>', headingText: 'Owned heading', leadText: 'Selected lead' }]
        });
      };
    JS
    source = "#{source.delete_suffix(outro)}#{reader_hook}#{outro}"
    page.add_script_tag(content: source)
    JSON.parse(page.evaluate('window.__tableLeadReader()'))
  end

  it 'restores only the exact uniquely selected adjacent lead and table pair' do
    with_url_page('https://catalogue.example.test/', document('<p>Fixture</p>')) do |page|
      reader(page)
      lead_tag = "<span data-test-table-lead='lead-0'>Selected lead</span>"
      table_tag = "<table data-test-table-lead='table-0'><tr><td>Value</td></tr></table>"
      samples = {
        positive: "<p>#{lead_tag}</p>#{table_tag}",
        absent_table: "<p>#{lead_tag}</p>",
        absent_lead: table_tag,
        separated: "<p>#{lead_tag}</p><p>Different context</p>#{table_tag}",
        altered: "<p>#{lead_tag} altered</p>#{table_tag}",
        duplicate: "<p>#{lead_tag}</p><p>#{lead_tag}</p>#{table_tag}"
      }
      samples.each do |name, html|
        output = page.evaluate_func('(html) => window.__tableLeadRestore(html)', html)
        expect(output.include?('<h3>Owned heading</h3>')).to eq(name == :positive), name.to_s
        expect(output).not_to include('data-test-table-lead')
      end
    end
  end

  it 'retains a visible heading immediately before the selected lead and data table' do
    html = document("<div><h3>About the catalogue</h3><span>#{lead}</span>#{table}</div>")
    with_url_page('https://catalogue.example.test/', html) do |page|
      before = page.evaluate('document.body.outerHTML')
      payload = extract_payload(page)
      root = Nokogiri::HTML5.fragment(payload.fetch('html'))
      expect(root.at_css('h3')&.text).to eq('About the catalogue')
      expect(payload.fetch('markdown')).to include('About the catalogue', lead, 'Observation 18')
      expect(page.evaluate('document.body.outerHTML')).to eq(before)
      expect(payload.fetch('html')).not_to include('data-fetchutil-reader-table-lead')
    end
  end

  it 'restores the heading when Readability wraps the selected span in a paragraph' do
    html = document("<div><h3>About the catalogue</h3><span>#{lead}</span>#{table}</div>")
    with_url_page('https://catalogue.example.test/', html) do |page|
      before = page.evaluate('document.body.outerHTML')
      result = reader(page)
      root = Nokogiri::HTML5.fragment(result.fetch('html'))
      expect(root.css('h3').map(&:text)).to eq(['About the catalogue'])
      expect(root.at_css('h3').next_element.name).to eq('p')
      expect(root.at_css('p').next_element.name).to eq('table')
      expect(result.fetch('html')).not_to include('data-fetchutil-reader-table-lead')
      expect(page.evaluate('document.body.outerHTML')).to eq(before)
    end
  end

  it 'does not restore hidden headings or headings inside navigation' do
    hidden = "<div><h3 style='display:none'>Hidden label</h3><span>#{lead}</span>#{table}</div>"
    navigation = "<nav><h3>Navigation label</h3><span>#{lead}</span>#{table}</nav>"
    with_url_page('https://catalogue.example.test/', document(hidden + navigation)) do |page|
      payload = extract_payload(page)
      expect(payload.fetch('html')).not_to include('Hidden label', 'Navigation label')
      expect(payload.fetch('markdown')).not_to include('Hidden label', 'Navigation label')
    end
  end

  it 'does not restore a selected table heading from a separate related-content owner' do
    html = document("<div class='related'><h3>Related catalogue</h3><span>#{lead}</span>#{table}</div>")
    with_url_page('https://catalogue.example.test/', html) do |page|
      result = reader(page)
      expect(result).to be_nil
    end
  end

  it 'does not discard a heading that Readability independently retains with a short lead' do
    html = document("<div><h3>Unselected heading</h3><span>Brief lead</span>#{table}</div>")
    with_url_page('https://catalogue.example.test/', html) do |page|
      result = reader(page)
      expect(result.fetch('html')).to include('Unselected heading', 'Brief lead', 'Observation 18')
      expect(result.fetch('html')).not_to include('data-fetchutil-reader-table-lead')
    end
  end

  it 'preserves pre-existing authored marker attributes while removing its own marker' do
    html = document("<div><h3>About the catalogue</h3><span data-fetchutil-reader-table-lead='authored'>#{lead}</span>#{table}</div>")
    with_url_page('https://catalogue.example.test/', html) do |page|
      result = reader(page)
      root = Nokogiri::HTML5.fragment(result.fetch('html'))
      expect(root.css('h3').map(&:text)).to eq(['About the catalogue'])
      expect(root.at_css('[data-fetchutil-reader-table-lead]')['data-fetchutil-reader-table-lead']).to eq('authored')
      expect(result.fetch('html')).not_to include('data-fetchutil-reader-table-lead-owned')
    end
  end
end
