# frozen_string_literal: true

require 'nokogiri'

RSpec.describe 'FetchUtil NetEase News extractor integration' do
  include_context 'extractor integration helpers'

  it 'ignores Latin link destinations when checking the script of Chinese reporting' do
    paragraphs = Array.new(4) do
      '<p>记者表示，这项研究记录了当地居民的生活变化，并解释相关部门如何开展调查和保护工作。</p>'
    end.join
    destination = "https://references.example/#{"long-latin-destination-" * 12}"
    html = <<~HTML
      <html lang="zh"><head><title>当地居民生活变化调查报告</title></head>
      <body><article><h1>当地居民生活变化调查报告</h1>
      #{paragraphs}<p>有关部门发布的<a href="#{destination}">完整报告</a>说明调查结果。</p>
      </article></body></html>
    HTML

    extract_from_url('https://publication.example/news/article/L8TIBH5N000189FH.html', html) do |payload|
      expect(payload['markdown']).to include(destination, '当地居民')
      expect_warnings(payload, exclude: ['url_content_mismatch'])
    end
  end

  it 'retains slug and language mismatch warnings for Latin reporting' do
    paragraphs = Array.new(4) do
      '<p>The researchers published detailed findings about coastal bird migration and described the observations in their report.</p>'
    end.join
    html = <<~HTML
      <html><head><title>Coastal bird migration</title></head>
      <body><article><h1>Coastal bird migration</h1>#{paragraphs}</article></body></html>
    HTML

    extract_from_url('https://publication.example/space/rocket-launch.html', html) do |payload|
      expect_warnings(payload, include: ['url_content_mismatch'])
    end

    extract_from_url('https://publication.example/fr/reportage/observations', html) do |payload|
      expect_warnings(payload, include: ['url_content_mismatch'])
    end
  end

  it 'still checks mismatched slugs when mixed-script reporting contains substantial Latin text' do
    paragraphs = Array.new(4) do
      '<p>研究报告说明 observations of migrating coastal birds and measurements recorded by the research team.</p>'
    end.join
    html = <<~HTML
      <html><head><title>Coastal bird migration</title></head>
      <body><article><h1>Coastal bird migration</h1>#{paragraphs}</article></body></html>
    HTML

    extract_from_url('https://publication.example/space/rocket-launch/mission-control.html', html) do |payload|
      expect(payload['markdown']).to include('研究报告', 'migrating coastal birds')
      expect_warnings(payload, include: ['url_content_mismatch'])
    end
  end

  it 'extracts 163.com article bodies without related recommendation lists' do
    html = <<~HTML
      <html lang="zh-CN">
        <head>
          <title>中国海军成功组织潜射战略导弹试射</title>
          <meta property="og:site_name" content="网易新闻">
          <meta name="description" content="中国海军1艘战略核潜艇成功发射1发携载训练模拟弹头的潜射战略导弹。">
        </head>
        <body>
          <div class="post_main">
            <h1 class="post_title">中国海军成功组织潜射战略导弹试射</h1>
            <div class="post_info">2026-07-06 18:09:22 来源: 央视新闻客户端 北京</div>
            <div class="post_content" id="content">
              <a class="post_top_tie_count" href="https://comment.tie.163.com/L162R68C0001899O.html">2948</a>
              <div class="post_top_share"><span class="post_top_share_title">分享至</span></div>
              <div class="post_body">
                <p>（原标题：中国海军成功组织潜射战略导弹试射）</p>
                <p>导弹出水瞬间</p>
                <p>7月6日12时01分，中国海军1艘战略核潜艇成功发射1发携载训练模拟弹头的潜射战略导弹，准确落入预定海域。</p>
                <p>此次发射训练检验了武器装备性能，达到了预期目的。</p>
                <p>图为导弹发射升空，现场组织严密，海空安全态势保持稳定。</p>
                <p>本文来源：央视新闻客户端 责任编辑：王晓易</p>
              </div>
              <div id="tie" class="tie-area"><h3>网易跟贴</h3><p>跟贴 191 参与 2948</p></div>
              <div class="post_recommends js-tab-mod">
                <div class="post_recommends_titles">
                  <div class="post_recommends_title active">相关推荐</div>
                  <div class="post_recommends_title">热点推荐</div>
                </div>
                <ul class="post_recommends_list">
                  <li class="post_recommend"><h3><a href="https://www.163.com/v/video/VW08JOD62.html">佩斯科夫：试射导弹是中国的主权权利中国不会对任何国家造成威胁</a></h3></li>
                  <li class="post_recommend"><h3><a href="https://www.163.com/v/video/VW08SCVUU.html">大胆开麦：乌外长称乌克兰需要全球数千枚爱国者储备导弹</a></h3></li>
                </ul>
              </div>
            </div>
          </div>
        </body>
      </html>
    HTML

    url = 'https://www.163.com/news/article/L162R68C0001899O.html'

    extract_from_url(url, html) do |payload|
      expect_content_type(payload, 'article')
      expect(payload['markdown']).to include('中国海军1艘战略核潜艇成功发射1发携载训练模拟弹头的潜射战略导弹')
      expect(payload['markdown']).to include('此次发射训练检验了武器装备性能')
      source = Nokogiri::HTML(html)
      expect(payload['title']).to eq(source.at_css('title').text)
      expect(payload['byline']).to eq(source.at_css('.post_info').text)
      reporting = source.css('.post_body p').map(&:text)
      expect(reporting).to all(satisfy { |paragraph| payload['markdown'].include?(paragraph) })
      expect(payload['excerpt']).to include(reporting.fetch(2))
      expect(payload['excerpt']).not_to eq('2948')
      expect(payload['markdown']).not_to include('[2948]')
      expect(payload['markdown']).not_to include('相关推荐')
      expect(payload['markdown']).not_to include('热点推荐')
      expect(payload['markdown']).not_to include('佩斯科夫：试射导弹')
      expect(payload['markdown']).not_to include('网易跟贴')
      expect_warnings(payload, exclude: %w[empty_extraction short_extraction url_content_mismatch consent_interstitial])
    end
  end

  it 'distinguishes an owned header count from authored numeric references and discussion' do
    paragraphs = Array.new(4) do |index|
      "<p>Reporting paragraph #{index}: the instruments preserve measurements and the authored source context without omitting findings.</p>"
    end.join
    html = <<~HTML
      <html><head><title>Measuring the river safely</title></head><body><article>
        <h1>Measuring the river safely</h1>
        <div>2026-07-06 18:09:22 Source: Field Research Desk</div>
        <a class="interaction-count" href="/comments/river">2948</a>
        <div class="article-body">#{paragraphs}
          <p>The authored discussion reference <a class="interaction-count" href="/comments/report">3107</a> documents the original observations.</p>
          <pre><code>interaction-count = 3107</code></pre>
        </div>
        <section id="comments"><div class="comment">
          <p>The reader reports a substantive correction to the sensor calibration used in the third observation.</p>
        </div></section>
      </article></body></html>
    HTML
    extract_from_url('https://dispatch.example/articles/river', html) do |payload|
      expect_content_type(payload, 'article')
      expect(payload['byline']).to eq('2026-07-06 18:09:22 Source: Field Research Desk')
      expect(payload['markdown']).not_to include('[2948]')
      expect(payload['markdown']).to include('[3107](https://dispatch.example/comments/report)')
      expect(payload['markdown']).to include('interaction-count = 3107', 'substantive correction to the sensor calibration')
      expect(payload['excerpt']).not_to eq('2948')
    end

    ambiguous = html.sub('Source: Field Research Desk</div>',
                         'Source: Field Research Desk</div><div>2026-07-07 08:11:00 Source: Another Desk</div>')
    extract_from_url('https://dispatch.example/articles/river', ambiguous) do |payload|
      expect_content_type(payload, 'article')
      expect(payload['byline']).to be_nil
      expect(payload['markdown']).to include('Reporting paragraph 3', 'substantive correction to the sensor calibration')
    end
  end
end
