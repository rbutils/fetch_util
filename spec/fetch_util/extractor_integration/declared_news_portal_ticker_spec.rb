# frozen_string_literal: true

RSpec.describe 'FetchUtil declared news portal adjacent reporting' do
  include_context 'extractor integration helpers'

  def declared_ticker_page(before: '', after: '')
    declarations = [
      { '@context' => 'https://schema.org', '@type' => 'NewsMediaOrganization',
        name: 'Published Daily', url: 'https://publication.example.test/' },
      { '@context' => 'https://schema.org', '@type' => 'WebSite',
        name: 'Published Daily', url: 'https://publication.example.test/' }
    ]
    <<~HTML
      <html><head><title>Published Daily</title>
      <meta property="og:site_name" content="Published Daily"><meta property="og:title" content="Published Daily">
      <link rel="canonical" href="https://publication.example.test/">
      <script type="application/ld+json">#{JSON.generate(declarations)}</script>
      </head><body><div id="page-shell">#{before}<div class="main-shell"><main>
      <h2><a href="/reports/one">First independently reported story</a></h2>
      <p>The first story includes complete reporting context.</p>
      <h2><a href="/reports/two">Second independently reported story</a></h2>
      <p>The second story includes complete reporting context.</p>
      </main></div>#{after}</div></body></html>
    HTML
  end

  def declared_ticker(id, headline, attributes: '')
    <<~HTML
      <div class="breaking-news"><div class="container"><div id="#{id}" class="carousel slide breaking-news-ticker" #{attributes}>
      <div class="breaking-label">Urgent</div><div class="carousel-inner">
      <div class="carousel-item active"><div class="title"><a href="/news/breaking##{id}">#{headline}</a></div>
      <span class="share"><a href="https://social.example.test/share">Share control</a></span></div>
      <div class="carousel-item" aria-hidden="true"><a href="/inactive/#{id}">Inactive slide must remain absent</a></div>
      <div class="carousel-item"><a href="/other/#{id}">Unselected slide must remain absent</a></div>
      </div></div></div></div>
    HTML
  end

  it 'retains active adjacent reporting in physical order without revealing controls or inactive slides' do
    before = declared_ticker('first', 'First urgent source headline') +
             declared_ticker('second', 'Second urgent source headline')
    after = declared_ticker('last', 'Last urgent source headline')
    html = declared_ticker_page(before: before, after: after)
    with_url_page('https://publication.example.test/', html) do |page|
      source = page.evaluate('document.body.outerHTML')
      payload = extract_payload(page)
      expect(page.evaluate('document.body.outerHTML')).to eq(source)
      expect(payload['portalRootEvidence']).to eq('canonicalCardCount' => 2, 'declaredNewsPortal' => true)
      %w[html markdown].each do |format|
        result = payload.fetch(format)
        positions = ['First urgent source headline', 'Second urgent source headline',
                     'First independently reported story', 'Last urgent source headline'].map { |text| result.index(text) }
        expect(positions).to all(be_a(Integer))
        expect(positions).to eq(positions.sort)
        %w[first second last].each { |id| expect(result).to include("/news/breaking##{id}") }
        expect(result).not_to include('Inactive slide must remain absent', 'Unselected slide must remain absent',
                                      'Share control', 'social.example.test/share')
      end
      expect(payload['byline']).to be_nil
      expect(payload['publishedTime']).to be_nil
    end
  end

  it 'retains visible disclosure tickers without exposing closed disclosure bodies' do
    closed = "<details><summary>Closed report summary</summary>#{declared_ticker("closed", "Closed body headline")}</details>"
    opened = "<details open><summary>Open report summary</summary>#{declared_ticker("open", "Open body headline")}</details>"
    summary = "<details><summary>#{declared_ticker("summary", "Visible summary headline")}</summary></details>"
    html = declared_ticker_page(before: closed + opened + summary)
    with_url_page('https://publication.example.test/', html) do |page|
      source = page.evaluate('document.body.outerHTML')
      payload = extract_payload(page)
      expect(page.evaluate('document.body.outerHTML')).to eq(source)
      %w[html markdown].each do |format|
        result = payload.fetch(format)
        expect(result).to include('Open body headline', '/news/breaking#open',
                                  'Visible summary headline', '/news/breaking#summary')
        expect(result).not_to include('Closed body headline', '/news/breaking#closed', 'Share control')
      end
    end
  end

  it 'declines hidden, inert, foreign, navigation and promotional carousel lookalikes' do
    hidden = declared_ticker('hidden', 'Hidden urgent headline', attributes: 'hidden')
    inert = declared_ticker('inert', 'Inert urgent headline', attributes: 'inert')
    aria_hidden = declared_ticker('aria', 'Aria-hidden urgent headline', attributes: 'aria-hidden="true"')
    foreign = declared_ticker('foreign', 'Foreign urgent headline').sub('/news/breaking#foreign',
                                                                        'https://foreign.example.test/news/breaking#foreign')
    navigation = "<nav>#{declared_ticker("navigation", "Navigation urgent headline")}</nav>"
    banner = "<header>#{declared_ticker("banner", "Banner urgent headline")}</header>"
    promotion = "<div class=\"advertisement\">#{declared_ticker("advert", "Advertising urgent headline")}</div>"
    newsletter = "<div class=\"newsletter-signup\">#{declared_ticker("newsletter", "Newsletter urgent headline")}</div>"
    unrelated = declared_ticker('unrelated', 'Unrelated carousel headline')
                .gsub('breaking-news', 'featured-content')
    html = declared_ticker_page(before: hidden + inert + aria_hidden + foreign + navigation + banner +
                                        promotion + newsletter + unrelated)
    extract_from_url('https://publication.example.test/', html) do |payload|
      expect(payload['portalRootEvidence']).to eq('canonicalCardCount' => 2, 'declaredNewsPortal' => true)
      %w[html markdown].each do |format|
        expect(payload.fetch(format)).to include('First independently reported story', 'Second independently reported story')
        expect(payload.fetch(format)).not_to include('Hidden urgent headline', 'Inert urgent headline',
                                                     'Aria-hidden urgent headline', 'Foreign urgent headline',
                                                     'Navigation urgent headline', 'Banner urgent headline',
                                                     'Advertising urgent headline', 'Newsletter urgent headline',
                                                     'Unrelated carousel headline', 'Share control')
      end
    end
  end

  it 'keeps every active report while rejecting mixed foreign, promotional and inactive material' do
    ticker = declared_ticker('mixed', 'First active mixed report').sub(
      '<span class="share">',
      '<div class="title"><a href="/news/second">Second active mixed report</a></div>' \
      '<div class="title"><a href="https://foreign.example.test/report">Foreign mixed report</a></div>' \
      '<div class="advertisement"><a href="/sponsor">Sponsored mixed report</a></div>' \
      '<div class="carousel-item"><a href="/nested">Nested unselected report</a></div>' \
      '<span class="share">'
    )
    extract_from_url('https://publication.example.test/', declared_ticker_page(before: ticker)) do |payload|
      %w[html markdown].each do |format|
        result = payload.fetch(format)
        expect(result).to include('First active mixed report', 'Second active mixed report')
        expect(result.index('First active mixed report')).to be < result.index('Second active mixed report')
        expect(result).not_to include('Foreign mixed report', 'Sponsored mixed report', 'Nested unselected report',
                                      'Share control', 'social.example.test/share')
      end
    end
  end

  it 'ignores controls that impersonate an active headline' do
    tracker = declared_ticker('control', 'Foreign control report').sub(
      '/news/breaking#control', 'https://foreign.example.test/report'
    ).sub(
      '<span class="share"><a href="https://social.example.test/share">Share control</a></span>',
      '<span class="share"><a href="/share">Misleading same-origin share</a></span>'
    )
    extract_from_url('https://publication.example.test/', declared_ticker_page(before: tracker)) do |payload|
      %w[html markdown].each do |format|
        expect(payload.fetch(format)).not_to include('Foreign control report', 'Misleading same-origin share')
      end
    end
  end

  it 'does not lose authored headlines just because their text occurs in a sharing token' do
    ticker = declared_ticker('ownership', 'Shareholders approve the merger').sub(
      '<a href="/news/breaking#ownership">Shareholders approve the merger</a>',
      '<a class="shareholder-report" href="/news/breaking#ownership">Shareholders approve the merger</a>'
    )
    extract_from_url('https://publication.example.test/', declared_ticker_page(before: ticker)) do |payload|
      %w[html markdown].each do |format|
        expect(payload.fetch(format)).to include('Shareholders approve the merger', '/news/breaking#ownership')
        expect(payload.fetch(format)).not_to include('Share control', 'social.example.test/share')
      end
    end
  end

  it 'retains a shareholder test identifier while excluding actual share controls' do
    ticker = declared_ticker('market', 'Shareholders approve the merger').sub(
      '<a href="/news/breaking#market">Shareholders approve the merger</a>',
      '<a data-testid="shareholder-report" href="/news/breaking#market">Shareholders approve the merger</a>'
    ).sub(
      '<span class="share"><a href="https://social.example.test/share">Share control</a></span>',
      '<span data-testid="shareButton"><a href="/share">Same-origin share control</a></span>'
    )
    extract_from_url('https://publication.example.test/', declared_ticker_page(before: ticker)) do |payload|
      %w[html markdown].each do |format|
        expect(payload.fetch(format)).to include('Shareholders approve the merger', '/news/breaking#market')
        expect(payload.fetch(format)).not_to include('Same-origin share control', '/share')
      end
    end
  end

  it 'excludes sponsored material even when its wrapper has an unrelated sharing substring' do
    ticker = declared_ticker('mixed-sponsor', 'Independent breaking report').sub(
      '<span class="share">',
      '<div class="shareholder-report sponsored-content"><a href="/special-offer">' \
      'Misleading sponsored offer</a></div>' \
      '<div class="shareholder-sponsored-content"><a href="/combined-class-offer">' \
      'Combined class sponsored offer</a></div>' \
      '<div data-testid="shareholder-sponsored-content"><a href="/combined-testid-offer">' \
      'Combined test identifier sponsored offer</a></div><span class="share">'
    )
    extract_from_url('https://publication.example.test/', declared_ticker_page(before: ticker)) do |payload|
      %w[html markdown].each do |format|
        result = payload.fetch(format)
        expect(result).to include('Independent breaking report', '/news/breaking#mixed-sponsor')
        expect(result).not_to include('Misleading sponsored offer', '/special-offer', 'Combined class sponsored offer',
                                      '/combined-class-offer', 'Combined test identifier sponsored offer',
                                      '/combined-testid-offer', 'Share control')
      end
    end
  end
end
