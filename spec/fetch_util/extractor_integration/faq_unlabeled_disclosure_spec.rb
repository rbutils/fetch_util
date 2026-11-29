# frozen_string_literal: true

require 'spec_helper'
require 'support/extractor_integration_helpers'
require 'nokogiri'

RSpec.describe 'Visible question and answer headings' do
  include_context 'extractor integration helpers'

  it 'retains repeated question headings and visible answers without publishing hidden answers or unrelated controls' do
    html = <<~HTML
      <html><head><title>Product guide</title><meta property="og:type" content="website"></head><body>
      <main><h1>Product guide</h1><p>This guide provides detailed information about the published product.</p>
      <section><h2>Frequently asked questions</h2><div class="accordion">
        <div class="accordion__item"><button type="button"><h3>Who can use it?</h3></button>
          <p>Anyone can use the published product and its documentation.</p></div>
        <div class="accordion__item"><button type="button"><h3>How is it installed?</h3></button>
          <p>Install the published product using the documented procedure.</p></div>
        <div class="accordion__item"><button type="button"><h3>Is support available?</h3></button>
          <p hidden>Secret unpublished support answer.</p></div>
      </div></section>
      <button type="button"><h3>Unrelated control?</h3></button>
      <p>The complete public conclusion remains available to readers.</p></main></body></html>
    HTML
    with_url_page('https://publication.example.test/', html) do |page|
      before = page.evaluate('document.body.innerHTML')
      payload = extract(page)
      [payload.fetch('html'), payload.fetch('markdown')].each do |content|
        expect(content).to include('Who can use it?', 'How is it installed?', 'Anyone can use', 'Install the published')
        expect(content).not_to include('Secret unpublished support answer', 'Unrelated control?')
      end
      expect(page.evaluate('document.body.innerHTML')).to eq(before)
    end
  end

  it 'preserves repeated visible questions on software project homepages' do
    html = <<~HTML
      <html><head><title>Open source framework</title><meta property="og:type" content="website"></head><body>
      <main><h1>Open source framework</h1><p>This open source framework provides a complete toolkit for developers.</p>
      <p><a href="https://github.com/example/framework">Source code</a>
      <a href="/docs/">Documentation</a><a href="/install/">Installation</a></p>
      <section><h2>Frequently asked questions</h2><div class="accordion">
      <div><button type="button"><h3>Who can use it?</h3></button><p>Everyone can use the public toolkit.</p></div>
      <div><button type="button"><h3>How is it installed?</h3></button><p>Follow the public installation guide.</p></div>
      </div></section><p>More public information remains available for all developers.</p></main></body></html>
    HTML
    with_url_page('https://publication.example.test/', html) do |page|
      payload = extract(page)
      [payload.fetch('html'), payload.fetch('markdown')].each do |content|
        expect(content).to include('Who can use it?', 'How is it installed?', 'Everyone can use', 'Follow the public')
      end
    end
  end
end
