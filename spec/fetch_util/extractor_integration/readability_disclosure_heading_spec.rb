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

  it 'preserves headings nested inside disclosure buttons in source order without closed answers' do
    labels = ['Field methods', 'Data sources', 'Field methods']
    material = labels.each_with_index.map do |label, index|
      <<~HTML
        <section><button type="button" aria-expanded="false" aria-controls="closed-nested-#{index}">
          <div><h3 id="nested-heading-#{index}">#{label}</h3><a href="#nested-heading-#{index}"><img src="/anchor.svg" alt=""></a></div>
          <svg aria-hidden="true" width="24" height="24"><path d="M0 0"></path></svg>
        </button><div id="closed-nested-#{index}" hidden><p>Nested closed answer #{index}</p></div></section>
      HTML
    end.join
    material += <<~HTML
      <section><button aria-expanded="true" aria-controls="nested-rich-open"><div>
        <a href="https://resources.example.test/earlier">Earlier resource</a>
        <h3 id="nested-rich-heading">Open <em>field</em> methods</h3>
        <a href="https://resources.example.test/supplement">Supplement<span aria-hidden="true"> Secret suffix</span></a>
        <a aria-hidden="true" href="https://resources.example.test/hidden">Hidden resource</a>
      </div></button><div id="nested-rich-open"><p>Complete open answer</p></div></section>
    HTML
    with_disclosure_article(material) do |native, markdown, _payload|
      [native, markdown].each do |document|
        expect(document.css('h3').map(&:text)).to eq(labels + ['Open field methods'])
        expect(document.css('h3 em').map(&:text)).to eq(['field'])
        expect(document.css('a[href="https://resources.example.test/supplement"]').map(&:text)).to eq(['Supplement'])
        expect(document.css('a[href="https://resources.example.test/earlier"]').map(&:text)).to eq(['Earlier resource'])
        expect(document.text.index('Earlier resource')).to be < document.text.index('Open field methods')
        expect(document.text.index('Open field methods')).to be < document.text.index('Supplement')
        expect(document.text).to include('Complete open answer')
        expect(document.text).not_to include('Nested closed answer', 'Hidden resource', 'Secret suffix')
      end
      expect(native.css('h3').map { |heading| heading['id'] }).to eq(
        %w[nested-heading-0 nested-heading-1 nested-heading-2 nested-rich-heading]
      )
    end
  end

  it 'does not promote nested hidden, menu, form, player or ambiguous controls' do
    material = <<~HTML
      <button aria-expanded="false" aria-haspopup="menu"><h3>Nested menu control</h3></button>
      <nav><button aria-expanded="false"><h3>Nested navigation control</h3></button></nav>
      <form><button aria-expanded="false"><h3>Nested form control</h3></button></form>
      <button hidden aria-expanded="false"><h3>Nested hidden control</h3></button>
      <button aria-expanded="false" aria-hidden="true"><h3>Nested accessibility-hidden control</h3></button>
      <button aria-expanded="false"><h3 hidden>Nested hidden heading</h3></button>
      <button aria-expanded="false"><h3>Partially <span hidden>hidden</span> heading</h3></button>
      <button aria-expanded="false"><h3>Play</h3></button>
      <button aria-expanded="false" role="switch"><h3>Nested switch control</h3></button>
      <button aria-expanded="false"><h3>Unrelated label</h3>Expand this panel</button>
      <button aria-expanded="false"><h3>Unsafe resource label</h3><a href="javascript:alert(1)">Unsafe resource</a></button>
      <button aria-expanded="false"><h3>Navigation resource label</h3><nav><a href="/navigation">Navigation resource</a></nav></button>
      <button aria-expanded="false"><h3>Image resource label</h3><img src="/chart.png" alt="Visible chart"></button>
      <button aria-expanded="false"><h3>First ambiguous label</h3><h3>Second ambiguous label</h3></button>
      <button><h3>Unrelated nested control</h3></button>
      <details><summary>Closed resources</summary>
      <button aria-expanded="false"><h3>Nested closed control</h3></button></details>
    HTML
    with_disclosure_article(material) do |native, markdown, _payload|
      [native, markdown].each do |document|
        expect(document.text).not_to include(
          'Nested menu control', 'Nested navigation control', 'Nested form control', 'Nested hidden control',
          'Nested accessibility-hidden control', 'Nested hidden heading', 'Partially hidden heading',
          'Play', 'Nested switch control', 'Unrelated label', 'Expand this panel', 'Unsafe resource label', 'Unsafe resource',
          'Navigation resource label', 'Navigation resource', 'Image resource label',
          'First ambiguous label', 'Second ambiguous label',
          'Unrelated nested control', 'Nested closed control'
        )
      end
    end
  end
end
