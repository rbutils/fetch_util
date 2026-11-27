# frozen_string_literal: true

RSpec.describe 'FetchUtil list description images in paragraphs' do
  include_context 'extractor integration helpers'

  it 'preserves visible image-only paragraph media without duplicating prose or card images' do
    html = <<~HTML
      <html><head><title>Development resources</title></head><body>
        <nav><p><img src="/navigation.png" alt="Navigation image"></p></nav>
        <main>
          <p><img src="/hero.png" alt="Release hero illustration"></p>
          <p>Read the introduction with <strong>important details</strong>
            <img src="/inline.png" alt="Inline illustration"></p>
          <p style="display:none"><img src="/hidden.png" alt="Hidden illustration"></p>
          <details><summary>Further details</summary><p><img src="/closed.png" alt="Closed illustration"></p></details>
          <section><h2>Resources</h2>
            <article><h3><a href="/alpha">Alpha development guide</a></h3><p><img src="/card.png" alt="Alpha illustration"></p><p>Explore the alpha development guidance and examples.</p></article>
            <article><h3><a href="/beta">Beta development guide</a></h3><p>Explore the beta development guidance and examples.</p></article>
            <article><h3><a href="/gamma">Gamma development guide</a></h3><p>Explore the gamma development guidance and examples.</p></article>
          </section>
        </main>
      </body></html>
    HTML

    with_url_page('https://resources.example/guides', html) do |page|
      before = page.evaluate('document.body.innerHTML')
      payload = extract_payload(page, reader_mode: false)
      markdown = payload['markdown']

      expect(markdown).to include('/hero.png', 'Release hero illustration', '/alpha', '/beta', '/gamma')
      expect(markdown.scan('/hero.png').length).to eq(1)
      expect(markdown.scan('/inline.png').length).to be <= 1
      expect(markdown.scan('/card.png').length).to be <= 1
      expect(markdown.index('/hero.png')).to be < markdown.index('/alpha')
      expect(markdown).not_to include('/navigation.png', '/hidden.png', '/closed.png')
      expect(page.evaluate('document.body.innerHTML')).to eq(before)
    end
  end

  it 'preserves separate linked images without duplicating image controls' do
    html = <<~HTML
      <html><head><title>Public information</title></head><body>
        <main><h1>Public information</h1>
          <p><a href="/poster"><img src="/poster.png" alt="Public event poster"></a></p>
          <p><img src="/second.png" alt="A second public image"></p>
          <p><a href="/image-control" role="button"><img src="/control.png" alt="Image control"></a></p>
          <article><h2><a href="/one">First public information record</a></h2></article>
          <article><h2><a href="/two">Second public information record</a></h2></article>
          <article><h2><a href="/three">Third public information record</a></h2></article>
        </main>
      </body></html>
    HTML

    with_url_page('https://information.example/public', html) do |page|
      payload = extract_payload(page, reader_mode: false)
      markdown = payload['markdown']

      expect(markdown).to include('/poster', '/poster.png', '/second.png', '/one', '/two', '/three')
      expect(markdown.scan('/poster.png').length).to eq(1)
      expect(markdown.scan('/second.png').length).to eq(1)
      expect(markdown.scan('/control.png').length).to be <= 1
    end
  end
end
