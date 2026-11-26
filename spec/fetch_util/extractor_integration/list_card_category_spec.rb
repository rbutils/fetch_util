# frozen_string_literal: true

RSpec.describe 'FetchUtil source-owned list card categories' do
  include_context 'extractor integration helpers'

  it 'retains distinct category and story links alongside the visible media' do
    html = <<~HTML
      <html><head><title>Public science stories</title></head><body>
        <nav><a href="/account">Unrelated site account</a></nav>
        <main><h1>Public science stories</h1>
          <article><h2><div><div><a href="/topics/oceans">Ocean and coasts</a></div></div></h2>
            <a href="/stories/marine-debris"><div><article><img src="/images/ocean.jpg" alt="A diver removing marine debris" title="Photo credit: Ocean researcher" srcset="/images/ocean-small.jpg 428w, /images/ocean.jpg 650w" sizes="100vw" width="650" height="365"></article></div></a>
            <div><a href="/stories/marine-debris">Four ways to clean up marine debris</a></div></article>
          <article><h2><a href="/topics/fisheries">Fisheries</a></h2>
            <a href="/stories/fish-survey"><div><article><img src="/images/fish.jpg" alt="Surveying fish in the ocean"></article></div></a>
            <div><a href="/stories/fish-survey">New coastal fish survey results published</a></div></article>
          <article><h2><a href="/topics/climate">Climate</a></h2>
            <a href="/stories/climate-data"><div><article><img src="/images/climate.jpg" alt="Climate data collection"></article></div></a>
            <a href="/stories/unrelated"><img src="/images/unrelated.jpg" alt="Unrelated image"></a>
            <a href="/stories/climate-data" style="display:none"><img src="/images/hidden.jpg" alt="Hidden image"></a>
            <div><a href="/stories/climate-data">Scientists publish new climate measurements</a></div></article>
          <article style="display:none"><h2><a href="/topics/hidden">Hidden category</a></h2>
            <a href="/stories/hidden">Hidden story</a></article>
        </main>
      </body></html>
    HTML

    with_url_page('https://science.example/', html) do |page|
      before = page.evaluate('document.body.innerHTML')
      payload = extract_payload(page, reader_mode: false)

      expect(payload['markdown']).to include(
        'Ocean and coasts', '/topics/oceans', '/stories/marine-debris', '/images/ocean.jpg',
        'Fisheries', '/topics/fisheries', '/stories/fish-survey', '/images/fish.jpg',
        'Climate', '/topics/climate', '/stories/climate-data', '/images/climate.jpg',
        '/stories/unrelated', '/images/unrelated.jpg'
      )
      expect(payload['markdown']).not_to include(
        'Hidden category', '/stories/hidden', 'Unrelated site account', '/images/hidden.jpg'
      )
      expect(page.evaluate('document.body.innerHTML')).to eq(before)
    end
  end

  it 'keeps each story image with its own record when cards share a topic' do
    html = <<~HTML
      <html><head><title>Public science stories</title></head><body>
        <main><h1>Public science stories</h1>
          <section><h2>Oceans</h2>
            <article><h3><a href="/topics/oceans">Ocean research</a></h3>
              <a href="/stories/first"><img src="/images/first.jpg" alt="First study"></a>
              <p><a href="/stories/first">First researchers publish ocean results</a></p></article>
            <article><h3><a href="/topics/oceans">Ocean research</a></h3>
              <a href="/stories/second"><img src="/images/second.jpg" alt="Second study"></a>
              <p><a href="/stories/second">Second researchers publish ocean results</a></p></article>
            <article><h3><a href="/topics/oceans">Ocean research</a></h3>
              <a href="/stories/third"><img src="/images/third.jpg" alt="Third study"></a>
              <p><a href="/stories/third">Third researchers publish ocean results</a></p></article>
          </section>
        </main>
      </body></html>
    HTML

    with_url_page('https://science.example/', html) do |page|
      before = page.evaluate('document.body.innerHTML')
      markdown = extract_payload(page, reader_mode: false)['markdown']

      expect(markdown).to include('/stories/first', '/images/first.jpg', '/stories/second',
                                  '/images/second.jpg', '/stories/third', '/images/third.jpg')
      %w[first second third].each do |story|
        record = markdown.lines.find { |line| line.include?("/stories/#{story}") }
        expect(record).to include("/images/#{story}.jpg")
        (%w[first second third] - [story]).each do |other|
          expect(record).not_to include("/images/#{other}.jpg")
        end
      end
      expect(page.evaluate('document.body.innerHTML')).to eq(before)
    end
  end
end
