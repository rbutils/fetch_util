# frozen_string_literal: true

require 'spec_helper'
require 'support/extractor_integration_helpers'
require 'nokogiri'
require 'open3'

RSpec.describe 'Plain Readability disclosure headings' do
  include_context 'extractor integration helpers'

  def with_disclosure_article(material)
    introduction = 'The field archive explains the complete observations collected across independent monitoring sites. ' \
                   'The published narrative describes the equipment, sampling dates and the uncertainty of each record. ' \
                   'Readers can use the questions below to navigate the material without assuming that closed answers are visible.'
    conclusion = 'The interpretation distinguishes observed changes from differences in measurement practice. ' \
                 'Independent comparisons remain available alongside their original limitations and complete provenance. ' \
                 'The archive does not replace the underlying evidence with an inferred or abbreviated answer.'
    html = <<~HTML
      <!doctype html><html><head><title>Field archive questions</title></head><body>
      <main><article><h1>Field archive questions</h1><p>#{introduction}</p>
      <section><h2>Observation questions</h2>#{material}</section>
      <section><h2>Interpretation</h2><p>#{conclusion}</p></section>
      </article></main></body></html>
    HTML
    with_url_page('https://archive.example.test/field-questions/', html) do |page|
      before = page.evaluate('document.body.outerHTML')
      payload = extract_payload(page, reader_mode: true)
      parser = "import sys\nfrom markdown_it import MarkdownIt\nprint(MarkdownIt('commonmark').enable('table').render(sys.stdin.read()))"
      parsed, error, status = Open3.capture3('python', '-c', parser, stdin_data: payload.fetch('markdown'))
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

  it 'retains the complete visible physical headings without opening collapsed answers' do
    questions = ['What background is necessary?', 'Which instruments were used?', 'What background is necessary?']
    material = <<~HTML
      <h3 aria-controls="closed-a"><button type="button" aria-expanded="false">
        <svg aria-hidden="true" width="24" height="24"><path d="M0 0"></path></svg>
        <div><div><span>What background is necessary?</span></div></div>
      </button></h3>
      <div id="closed-a" hidden><p>Closed answer alpha</p></div>
      <h3><button type="button" aria-expanded="true" aria-controls="open-b">Which instruments were used?</button></h3>
      <div id="open-b"><p>The instruments include temperature sensors and independent calibration records.</p></div>
      <h3><button type="button" aria-expanded="false" aria-controls="closed-c">What background is necessary?</button></h3>
      <div id="closed-c" hidden><p>Closed answer gamma</p></div>
    HTML
    with_disclosure_article(material) do |native, markdown, _payload|
      [native, markdown].each do |document|
        expect(document.css('h3').map(&:text)).to eq(questions)
        expect(document.text).to include('The instruments include temperature sensors and independent calibration records.')
        expect(document.text).not_to include('Closed answer alpha', 'Closed answer gamma')
      end
    end
  end

  it 'does not turn hidden, menu, form, player or unrelated controls into headings' do
    material = <<~HTML
      <h3><button aria-expanded="false" aria-haspopup="menu">Menu control</button></h3>
      <h3><button aria-expanded="false">Play</button></h3>
      <h3 hidden><button aria-expanded="false">Hidden question?</button></h3>
      <h3><button aria-expanded="false" aria-hidden="true">Accessibility-hidden question?</button></h3>
      <div inert><h3><button aria-expanded="false">Inert question?</button></h3></div>
      <nav><h3><button aria-expanded="false">Navigation question?</button></h3></nav>
      <form><h3><button aria-expanded="false">Form question?</button></h3></form>
      <h3>Published heading <button aria-expanded="false">Expand</button></h3>
      <button aria-expanded="false">Unrelated control</button>
      <details><summary>Closed resources</summary><h3><button aria-expanded="false">Closed question?</button></h3></details>
    HTML
    with_disclosure_article(material) do |native, markdown, _payload|
      [native, markdown].each do |document|
        expect(document.text).to include('Published heading')
        expect(document.text).not_to include(
          'Menu control', 'Play', 'Hidden question?', 'Accessibility-hidden question?', 'Inert question?',
          'Navigation question?', 'Form question?', 'Expand', 'Unrelated control', 'Closed question?'
        )
      end
    end
  end
end
