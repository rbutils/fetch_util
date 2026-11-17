# frozen_string_literal: true

require 'spec_helper'
require 'nokogiri'
require 'support/extractor_integration_helpers'

RSpec.describe 'Authored inline action resources' do
  include_context 'extractor integration helpers'

  it 'preserves complete list, definition and cell prose references while removing actual action controls' do
    html = <<~HTML
      <html><head><title>Reference operations</title><meta name="generator" content="MkDocs 1.6"></head><body>
      <main class="md-main"><article class="md-content__inner md-typeset"><h1>Reference operations</h1>
      <p>These operations are documented resources rather than interface buttons. Preserve every word and destination.</p>
      <ul><li>Import, export, and <a href="/subscriptions">subscribe</a> to published resource lists.</li></ul>
      <dl><dt>Recovery</dt><dd>Read how to <a href="/recovery">save</a> the complete record.</dd></dl>
      <table><tr><th>Operation</th><th>Reference</th></tr><tr><td>Resources</td>
      <td>Learn to <a href="/sharing">share</a> the published collection.</td></tr></table>
      <div role="toolbar"><a href="/subscribe-control">Subscribe</a><button>Share</button></div>
      </article></main></body></html>
    HTML
    with_url_page('https://docs.publication.example.test/operations/', html) do |page|
      before = page.evaluate('document.body.innerHTML')
      payload = extract(page)
      [payload.fetch('html'), payload.fetch('markdown')].each do |content|
        expect(content).to include('https://docs.publication.example.test/subscriptions',
                                   'https://docs.publication.example.test/recovery',
                                   'https://docs.publication.example.test/sharing')
        expect(content).not_to include('subscribe-control')
      end
      expect(payload.fetch('markdown')).to include('Import, export, and [subscribe]', 'Read how to [save]', 'Learn to [share]')
      expect(page.evaluate('document.body.innerHTML')).to eq(before)
    end
  end

  [true, false].each do |reader_mode|
    it "preserves described leading list references with reader mode #{reader_mode}" do
      html = <<~HTML
        <html><head><title>Application resources</title></head><body><main><article>
        <h1>Application resources</h1>
        <p>These applications provide independent resources for the published system.
           Each entry names a resource and explains how it contributes to the installation.</p>
        <ul>
          <li><a href="/applications/edit">edit</a> - Used to edit provisioning files and XML.</li>
          <li><a href="/applications/share"><span>share</span></a>: Distributes complete public records.</li>
          <li><a href="/applications/edit">edit</a> — An independent instance for another installation.</li>
          <li><a href="/applications/status">status</a> - Shows the normal application state.</li>
        </ul>
        <p>The following notes describe the remaining operations and protect the surrounding article.</p>
        </article></main></body></html>
      HTML

      with_url_page('https://resources.example.test/applications/', html) do |page|
        before = page.evaluate('document.body.innerHTML')
        payload = extract(page, reader_mode: reader_mode)
        document = Nokogiri::HTML5(payload.fetch('html'))
        links = document.css('li a[href]').map { |link| [link.text.strip, link['href']] }
        base = 'https://resources.example.test/applications'
        expect(links).to eq([
                              ['edit', "#{base}/edit"],
                              ['share', "#{base}/share"],
                              ['edit', "#{base}/edit"],
                              ['status', "#{base}/status"]
                            ])
        markdown = payload.fetch('markdown')
        expect(markdown.scan("[edit](#{base}/edit)").length).to eq(2)
        expect(markdown).to include("[share](#{base}/share)", "[status](#{base}/status)",
                                    'Used to edit provisioning files and XML.',
                                    'Distributes complete public records.',
                                    'An independent instance for another installation.',
                                    'Shows the normal application state.')
        expect(page.evaluate('document.body.innerHTML')).to eq(before)
      end
    end
  end

  it 'does not promote controls, hidden links, unsafe destinations or undescribed actions' do
    html = <<~HTML
      <html><head><title>Resource actions</title></head><body><main><article>
      <h1>Resource actions</h1>
      <p>These published notes explain the application resources and distinguish interface actions
         from actual links to independent resources in this document.</p>
      <ul>
        <li><a href="/genuine">edit</a> - A described application resource.</li>
        <li><a href="/plain-control">edit</a></li>
        <li><a href="/button-control" role="button">edit</a> - Open the interface control.</li>
        <li><a href="/disclosure-control" aria-controls="panel">edit</a> - Open the panel.</li>
        <li><a href="javascript:alert(1)">edit</a> - An unsafe script destination.</li>
        <li hidden><a href="/hidden">edit</a> - An unpublished application.</li>
      </ul>
      <div role="toolbar"><ul><li><a href="/toolbar">edit</a> - Change this page.</li></ul></div>
      <details><summary>More</summary><ul><li><a href="/closed">edit</a> - Closed content.</li></ul></details>
      <p>The final explanation stays visible outside all controls and hidden items.</p>
      </article></main></body></html>
    HTML

    with_url_page('https://resources.example.test/actions/', html) do |page|
      before = page.evaluate('document.body.innerHTML')
      payload = extract(page)
      [payload.fetch('html'), payload.fetch('markdown')].each do |content|
        expect(content).to include('https://resources.example.test/genuine')
        expect(content).not_to include('/plain-control', '/button-control', '/disclosure-control',
                                       'javascript:alert', '/hidden', '/toolbar', '/closed')
      end
      expect(page.evaluate('document.body.innerHTML')).to eq(before)
    end
  end
end
