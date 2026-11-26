# frozen_string_literal: true

RSpec.describe 'FetchUtil generic focal comment ownership' do
  include_context 'extractor integration helpers'

  it 'keeps every visible comment and reply only from the verified focal article thread' do
    html = <<~HTML
      <html><head><title>Refund update | Example News</title>
        <link rel="canonical" href="https://publisher.example/articles/refund-123456">
        <meta property="og:type" content="NewsArticle">
        <script type="application/ld+json">
          {"@type":"NewsArticle","headline":"Refund update","mainEntityOfPage":"https://publisher.example/articles/refund-123456"}
        </script>
      </head><body><main><div class="article-page">
        <article><h1>Refund update</h1><p>The published update explains the latest refund information in detail. Readers can review the eligibility rules, the expected schedule, the support channels available during processing, and the steps needed to check an account without repeating a request. The article also clarifies that each case is reviewed individually and that an earlier notification may arrive before funds settle.</p></article>
        <div class="article-comment-wrap">
        <section class="card"><h2>Other suggested reading</h2>
          <a href="/articles/another-report">A separate recommended article</a>
          <p>This summary belongs to the recommendation, not the discussion.</p></section>
        <section id="comments" class="comments">
          <div class="comment-item" id="comment-one">
            <a class="comment-author" href="/users/reader-one">Reader One</a>
            <p>嗯，我也遇到了同样的问题。</p><time datetime="2026-08-24">August 24, 2026</time>
            <span class="comment-location">Guizhou</span><a href="/comment/one">Source link</a>
            <div class="reply-list"><div class="reply-item">
              <a class="reply-author" href="/users/author-two">Author Two</a>
              <p>谢谢补充，我会继续跟进这项退款进度。</p><time datetime="2026-08-25">August 25, 2026</time>
              <a href="/comment/reply">Reply source</a>
            </div></div>
          </div>
          <div class="comment-item" id="comment-two">
            <a class="comment-author" href="/users/reader-three">Reader Three</a>
            <p>I received the same update from support yesterday.</p><time datetime="2026-08-26">August 26, 2026</time>
          </div>
          <div class="comment-item" id="comment-three">
            <footer><span class="comment-author">Reader without a profile</span>
              <time datetime="2026-08-27">August 27, 2026</time><a href="#comments">Whole discussion</a></footer>
            <p>短い補足です。</p>
          </div>
          <div class="comment-item" id="comment-image">
            <span>Image contributor</span><img src="/reader-evidence.jpg" alt="A reader's survey image">
            <time datetime="2026-08-28">August 28, 2026</time>
          </div>
        </section>
        <section id="comments-followup" class="comments-area"><div class="thread-comment">
          <span>Follow-up reader</span><p>The later discussion remains owned by this same article.</p>
        </div></section>
        <section id="comments-custom" class="comments">
          <reader-comment><span>Custom tag reader</span>
            <div slot="comment">This short custom-element comment is part of the same discussion.</div>
          </reader-comment>
        </section>
        <aside><section class="comments"><div class="comment-item">
          <a href="/users/sidebar">Sidebar reader</a><p>This sidebar discussion belongs to another item.</p>
        </div></section></aside>
        <section id="hidden-comments" class="comments" style="display:none"><div class="comment-item">
          <a href="/users/hidden">Hidden reader</a><p>This comment is not visible.</p>
        </div></section>
        <section class="comments-promo"><a href="/sign-in">Sign in</a><p>Join the discussion after signing in.</p></section>
        <form class="comment-form"><textarea placeholder="Write a comment"></textarea><button>Submit</button></form>
        <section id="empty-thread" class="comments"><form><textarea placeholder="No posted comment"></textarea></form></section>
        </div>
      </div></main></body></html>
    HTML

    with_url_page('https://publisher.example/articles/refund-123456', html) do |page|
      before = page.evaluate('document.body.innerHTML')
      payload = extract_payload(page, reader_mode: false)

      expect_content_type(payload, 'article')
      expect(payload['html']).to include(
        'Reader One', '嗯，我也遇到了同样的问题。', 'Author Two',
        '谢谢补充，我会继续跟进这项退款进度。', 'Reader Three',
        'Reader without a profile', '短い補足です。', 'Image contributor',
        '/reader-evidence.jpg', 'Follow-up reader', 'Custom tag reader',
        'This short custom-element comment', 'August 24, 2026',
        'Guizhou', '/comment/one', '/comment/reply'
      )
      expect(payload['markdown']).to include(
        'Reader One', '嗯，我也遇到了同样的问题。', 'Author Two',
        'Reader Three', 'August 24, 2026', 'Guizhou',
        'Reader without a profile', '短い補足です。',
        'Image contributor', '/reader-evidence.jpg',
        'Follow-up reader', 'Custom tag reader',
        'This short custom-element comment', '/comment/one', '/comment/reply'
      )
      expect(payload['markdown']).not_to include(
        'Sidebar reader', 'Hidden reader', 'Join the discussion',
        'Write a comment', 'This sidebar discussion', 'No posted comment',
        'Other suggested reading', 'A separate recommended article', 'This summary belongs to the recommendation'
      )
      expect(payload['html']).to include('id="comments"')
      expect(payload['markdown']).to include('August 27, 2026', 'https://publisher.example/articles/refund-123456#comments')
      expect(page.evaluate('document.body.innerHTML')).to eq(before)

      ordered = ['The published update', 'Reader One', '嗯，我也遇到了同样的问题。', 'Author Two',
                 '谢谢补充，我会继续跟进这项退款进度。', 'Reader Three', 'Reader without a profile',
                 'Image contributor', 'Follow-up reader', 'Custom tag reader']
      positions = ordered.map { |text| payload['html'].index(text) }
      expect(positions).not_to include(nil)
      expect(positions).to eq(positions.sort)
    end
  end

  it 'does not attach a collection discussion to any individual record' do
    records = (1..3).map do |index|
      <<~HTML
        <article><h2><a href="/story/report-#{index}00001">Independent report #{index}</a></h2>
          <p>Each story has its own summary and belongs to the larger reporting section.</p></article>
      HTML
    end.join
    html = <<~HTML
      <html><head><title>Latest reports | Example News</title></head><body>
        <main><h1>Latest reports</h1>#{records}
        </main><aside>
          <section id="comments"><div class="comment-item"><a href="/users/list">List reader</a>
            <p>This discussion does not belong to an individual story.</p></div></section>
        </aside></body></html>
    HTML

    with_url_page('https://publisher.example/section/latest', html) do |page|
      payload = extract_payload(page)

      expect_content_type(payload, 'list')
      expect(payload['markdown']).not_to include('List reader', 'does not belong to an individual story')
    end
  end

  it 'preserves the visible discussion explicitly linked from a focal article body across separate page branches' do
    html = <<~HTML
      <html><head><title>A public update | Example News</title>
        <link rel="canonical" href="https://publisher.example/story/public-update">
        <meta property="og:type" content="article">
        <meta property="og:title" content="A public update">
        <script type="application/ld+json">
          {"@type":"NewsArticle","headline":"A public update","mainEntityOfPage":"https://publisher.example/story/public-update"}
        </script>
      </head><body>
        <div class="publication-header">
          <div class="article--header"><header><h1>A public update</h1></header></div>
        </div>
        <div class="publication-body">
          <div class="article--content article--content-free">
            <p>The public update describes the decisions made by the local council and explains
            how those decisions affect residents. It details the implementation schedule, the
            public meetings already held, and the next steps for people seeking further information.</p>
          </div>
          <div class="physical-article-body">
            <div class="social-column"><ul><li><a href="#discussion-anchor" title="View comments">Discussion</a></li></ul></div>
            <div class="article-column"><div class="article--content article--content-paid"><p>Officials said that additional guidance will be published when the work begins,
            and that residents will be able to follow its progress throughout the coming year.</p></div>
            </div>
            <div class="advertising-column">Advertising</div>
          </div>
        </div>
        <div class="other-page-branch"><section class="comments">
          <span id="discussion-anchor"></span>
          <section class="oBody"><div class="cRow" itemscope itemtype="https://schema.org/Comment">
            <span itemprop="author">Visible reader</span><span itemprop="text">This is a visible response to the article.</span>
            <div class="reply-item" style="display:none"><span>Hidden respondent</span>
              <p>This hidden reply must never appear in the extracted result.</p></div>
          </div></section>
        </section></div>
        <aside><section class="comments"><div class="comment-item"><span>Sidebar reader</span>
          <p>This unrelated discussion must remain outside the focal article.</p></div></section></aside>
      </body></html>
    HTML

    with_url_page('https://publisher.example/story/public-update', html) do |page|
      before = page.evaluate('document.body.innerHTML')
      payload = extract_payload(page, reader_mode: false)

      expect_content_type(payload, 'article')
      expect(payload['html']).to include('Visible reader', 'This is a visible response')
      expect(payload['markdown']).to include('Visible reader', 'This is a visible response')
      expect(payload['html']).not_to include('Hidden respondent', 'Sidebar reader')
      expect(payload['markdown']).not_to include('Hidden respondent', 'Sidebar reader')
      expect(page.evaluate('document.body.innerHTML')).to eq(before)
    end
  end

  it 'does not attach a thread when a split article links to an ambiguous fragment' do
    html = <<~HTML
      <html><head><title>A public update</title>
        <link rel="canonical" href="https://publisher.example/story/public-update">
        <script type="application/ld+json">
          {"@type":"NewsArticle","headline":"A public update","mainEntityOfPage":"https://publisher.example/story/public-update"}
        </script>
      </head><body>
        <div class="article--header"><h1>A public update</h1></div>
        <div class="physical-article-body">
          <div class="article--content"><p>The public update describes the local council's decisions,
            the implementation schedule, the meetings already held, and the next steps for residents
            seeking additional guidance about the work planned for the coming year.</p></div>
          <a href="#discussion-anchor">Discussion</a>
        </div>
        <div id="discussion-anchor">An unrelated duplicate target</div>
        <section class="comments"><span id="discussion-anchor"></span>
          <div class="comment-item"><span>Ambiguous reader</span>
            <p>This discussion has an ambiguous fragment target.</p></div>
        </section>
      </body></html>
    HTML

    with_url_page('https://publisher.example/story/public-update', html) do |page|
      before = page.evaluate('document.body.innerHTML')
      payload = extract_payload(page, reader_mode: false)

      expect_content_type(payload, 'article')
      expect(payload['markdown']).not_to include('Ambiguous reader', 'ambiguous fragment target')
      expect(page.evaluate('document.body.innerHTML')).to eq(before)
    end
  end

  it 'does not attach a discussion linked only by a separate embedded article' do
    html = <<~HTML
      <html><head><title>A public update</title>
        <link rel="canonical" href="https://publisher.example/story/public-update">
        <script type="application/ld+json">
          {"@type":"NewsArticle","headline":"A public update","mainEntityOfPage":"https://publisher.example/story/public-update"}
        </script>
      </head><body>
        <div class="article--header"><h1>A public update</h1></div>
        <div class="physical-article-body">
          <div class="article--content"><p>The public update describes the local council's decisions,
            the implementation schedule, the meetings already held, and the next steps for residents
            seeking additional guidance about the work planned for the coming year.</p></div>
          <article><a href="#foreign-discussion">Another story's discussion</a></article>
        </div>
        <section class="comments"><span id="foreign-discussion"></span>
          <div class="comment-item"><span>Foreign reader</span>
            <p>This response belongs to an entirely different embedded article.</p></div>
        </section>
      </body></html>
    HTML

    with_url_page('https://publisher.example/story/public-update', html) do |page|
      payload = extract_payload(page, reader_mode: false)

      expect_content_type(payload, 'article')
      expect(payload['markdown']).not_to include('Foreign reader', 'entirely different embedded article')
    end
  end

  it 'does not attach a linked discussion inside a separate article' do
    html = <<~HTML
      <html><head><title>A public update</title>
        <link rel="canonical" href="https://publisher.example/story/public-update">
        <script type="application/ld+json">
          {"@type":"NewsArticle","headline":"A public update","mainEntityOfPage":"https://publisher.example/story/public-update"}
        </script>
      </head><body>
        <div class="article--header"><h1>A public update</h1></div>
        <div class="physical-article-body">
          <div class="article--content"><p>The public update describes the local council's decisions,
            the implementation schedule, the meetings already held, and the next steps for residents
            seeking additional guidance about the work planned for the coming year.</p></div>
          <a href="#foreign-discussion">Discussion</a>
        </div>
        <article><section class="comments"><span id="foreign-discussion"></span>
          <div class="comment-item"><span>Foreign article reader</span>
            <p>This response belongs to an entirely different article.</p></div>
        </section></article>
      </body></html>
    HTML

    with_url_page('https://publisher.example/story/public-update', html) do |page|
      payload = extract_payload(page, reader_mode: false)

      expect_content_type(payload, 'article')
      expect(payload['markdown']).not_to include('Foreign article reader', 'entirely different article')
    end
  end

  it 'does not treat an unrelated fragment link as an article discussion link' do
    html = <<~HTML
      <html><head><title>A public update</title>
        <link rel="canonical" href="https://publisher.example/story/public-update">
        <script type="application/ld+json">
          {"@type":"NewsArticle","headline":"A public update","mainEntityOfPage":"https://publisher.example/story/public-update"}
        </script>
      </head><body>
        <div class="article--header"><h1>A public update</h1></div>
        <div class="physical-article-body">
          <div class="article--content"><p>The public update describes the local council's decisions,
            the implementation schedule, the meetings already held, and the next steps for residents
            seeking additional guidance about the work planned for the coming year.</p></div>
          <a href="#community">Visit the community</a>
        </div>
        <section class="comments"><span id="community"></span>
          <div class="comment-item"><span>Community reader</span>
            <p>This is a separate community discussion rather than a response to the report.</p></div>
        </section>
      </body></html>
    HTML

    with_url_page('https://publisher.example/story/public-update', html) do |page|
      payload = extract_payload(page, reader_mode: false)

      expect_content_type(payload, 'article')
      expect(payload['markdown']).not_to include('Community reader', 'separate community discussion')
    end
  end
end
