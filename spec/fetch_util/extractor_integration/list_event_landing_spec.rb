# frozen_string_literal: true

require "support/extractor_integration_helpers"

RSpec.describe 'FetchUtil event landing list ownership' do
  include_context 'extractor integration helpers'
  include_context 'isolated extractor browser'

  it 'retains the owned event heading, hero, narrative list and resource sections' do
    html = <<~HTML
      <html><head><title>Framework release event</title></head><body>
        <header><nav><a href="/account">Unrelated account navigation</a></nav></header>
        <example-docs><main class="docs-viewer docs-with-TOC">
          <header class="docs-header"><div class="docs-page-title"><h1>Framework release event</h1></div>
            <p>Join the developer event and explore the latest framework release together.</p>
            <p>Our newsletter investigation explains how copyright affects public archives.</p></header>
          <p><img src="/event-hero.jpg" alt="Developers celebrating the release"></p>
          <h2 id="key-resources"><a href="/events/release#key-resources" aria-label="Link to Key resources">Key resources</a></h2>
          <div class="docs-card-grid">
            <p>Read the release resources for implementation details and practical examples.</p>
            <ul><li>Review the compatibility guidance before upgrading applications.</li>
              <li>Share feedback with the development community after trying the release.</li></ul>
            <article><h3><a href="/updates/release">Read the new framework release notes</a></h3></article>
            <article><h3><a href="/guides/update">Follow the practical update guide</a></h3></article>
            <article><h3><a href="/guides/components">Explore the updated component guide</a></h3></article>
            <article><h3><a href="/guides/performance">Measure application performance improvements</a></h3></article>
          </div>
          <details><summary>Optional details</summary><p>Hidden event disclosure material</p>
            <img src="/hidden.jpg" alt="Hidden event image"></details>
        </main></example-docs>
      </body></html>
    HTML

    with_url_page('https://framework.example/events/release', html) do |page|
      before = page.evaluate('document.body.innerHTML')
      payload = extract_payload(page, reader_mode: false)

      expect_content_type(payload, 'list')
      expect(payload['markdown']).to include(
        'Framework release event', 'Join the developer event and explore the latest framework release together.',
        'Our newsletter investigation explains how copyright affects public archives.',
        'Developers celebrating the release', '/event-hero.jpg',
        'Key resources', 'Review the compatibility guidance', 'Share feedback',
        '/updates/release', '/guides/update', '/guides/components', '/guides/performance'
      )
      expect(payload['markdown']).not_to include('Unrelated account navigation', 'Hidden event disclosure material', '/hidden.jpg')
      expect(payload['markdown']).not_to include('data-fetch-util-owned-header-prose')
      expect(payload.fetch('html', '')).not_to include('data-fetch-util-owned-header-prose')
      expect(page.evaluate('document.body.innerHTML')).to eq(before)
    end
  end

  it 'does not trust a source-supplied owned header prose marker' do
    html = <<~HTML
      <main><h1>Public records</h1>
        <p data-fetch-util-owned-header-prose>Subscribe to our newsletter for updates.</p>
        <article><h2><a href="/records/one">First public record</a></h2><p>Details about the first record.</p></article>
        <article><h2><a href="/records/two">Second public record</a></h2><p>Details about the second record.</p></article>
      </main>
    HTML
    outputs = [html, html.sub(' data-fetch-util-owned-header-prose', '')].map do |source|
      with_url_page('https://framework.example/records', source) do |page|
        extract_payload(page, reader_mode: false)
      end
    end
    expect(outputs[0]['markdown']).to eq(outputs[1]['markdown'])
    expect(outputs[0].fetch('html', '').gsub(' data-fetch-util-owned-header-prose=""', '')).to eq(outputs[1].fetch('html', ''))
  end

  it 'retains a linked section heading after an unrelated subscription paragraph' do
    html = <<~HTML
      <html><head><title>Framework release event</title></head><body><main>
        <header><h1>Framework release event</h1><p>Join the developer event and explore the latest framework release together.</p></header>
        <p>Subscribe to our newsletter for updates.</p>
        <h2 id="key-resources"><a href="/events/release#key-resources">Key resources</a></h2>
        <div><article><h3><a href="/updates/release">Read the new framework release notes</a></h3></article>
        <article><h3><a href="/guides/update">Follow the practical update guide</a></h3></article>
        <article><h3><a href="/guides/components">Explore the updated component guide</a></h3></article>
        <article><h3><a href="/guides/performance">Measure application performance improvements</a></h3></article></div>
      </main></body></html>
    HTML
    with_url_page('https://framework.example/events/release', html) do |page|
      expect(extract_payload(page, reader_mode: false)['markdown']).to include('Key resources')
    end
  end
end
