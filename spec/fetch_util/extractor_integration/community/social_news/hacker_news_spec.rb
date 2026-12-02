# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'FetchUtil extractor integration - Hacker News' do
  include_context 'extractor integration helpers'

  it 'preserves dated plain-header comments without inventing indentation' do
    html = <<~HTML
      <html><head><title>Archived discussion - Open Forum</title></head><body>
      <table><tr><td><table>
      <tr><td><table><tr><td><span>alice on Oct 9, 2006 | next [–]</span><div><p>First archived comment.</p></div></td></tr></table></td></tr>
      <tr><td><table><tr><td><span>bob on Feb 25, 2007 | parent | next [–]</span><div><p>Second archived comment with <a href="/citation">a citation</a>.</p><pre>quoted_code()</pre></div></td></tr></table></td></tr>
      <tr><td><table><tr><td><span>carol on Mar 1, 2007 | root | parent [–]</span><div>sure</div></td></tr></table></td></tr>
      </table></td></tr></table></body></html>
    HTML
    with_url_page('https://discussion.example.test/archived', html) do |page|
      payload = FetchUtil::Extractor.new.extract(page)
      markdown = payload.fetch('markdown')
      material = ['First archived comment.', 'Second archived comment with', 'quoted_code()', 'sure']
      material.each { |text| expect(markdown.scan(Regexp.new(Regexp.escape(text))).length).to eq(1) }
      positions = material.map { |text| markdown.index(text) }
      expect(positions.each_cons(2).all? { |left, right| left < right }).to be(true)
      expect(markdown).to include('[a citation](https://discussion.example.test/citation)')
      expect(markdown.scan(/^### /).length).to eq(3)
      expect(markdown).not_to match(/^#### /)
    end
  end

  def hacker_news_fixture(name)
    fixture_contents(File.expand_path("../../../../fixtures/#{name}", __dir__))
  end

  it 'extracts item threads with story text, source links, and nested comments' do
    extract_from_url('https://news.ycombinator.com/item?id=100', hacker_news_fixture('hacker_news_item_thread.html')) do |payload|
      expect(payload).to include('contentType' => 'social', 'socialKind' => 'thread', 'platform' => 'Hacker News',
                                 'handle' => 'alice', 'score' => 42, 'replyCount' => 2, 'community' => nil)
      expect(payload['markdown']).to include('[Sample parser note](https://example.test/parser)')
      expect(payload['markdown']).to include('Fixture text keeps `code` intact.')
      expect(payload['markdown']).to include('### bob (2 hours ago)')
      expect(payload['markdown']).to include('#### carol (1 hour ago)')
    end
  end

  it 'keeps comment-only and deleted item pages as social posts' do
    extract_from_url('https://news.ycombinator.com/item?id=101', hacker_news_fixture('hacker_news_comment_deleted.html')) do |payload|
      expect(payload).to include('contentType' => 'social', 'socialKind' => 'post', 'platform' => 'Hacker News',
                                 'handle' => 'dave', 'replyCount' => nil, 'score' => nil)
      expect(payload['markdown']).to include('Comment content is retained.')
      expect(payload['markdown']).to include('### Deleted comment')
      expect(payload['markdown']).to include('[deleted]')
    end
  end

  it 'extracts signed-out section feeds only when multiple HN story rows exist' do
    extract_from_url('https://news.ycombinator.com/ask', hacker_news_fixture('hacker_news_feed.html')) do |payload|
      expect(payload).to include('contentType' => 'social', 'socialKind' => 'feed', 'platform' => 'Hacker News',
                                 'community' => 'Ask HN')
      expect(payload['markdown']).to include('[Ask HN: How do you document small systems?](https://example.test/docs)')
      expect(payload['markdown']).to include('18 points - by erin')
      expect(payload['html']).to include('<tr class="athing"', '<td>')
    end
  end

  it 'extracts the native homepage table as a social feed' do
    extract_from_url('https://news.ycombinator.com/', hacker_news_fixture('hacker_news_homepage.html')) do |payload|
      expect(payload).to include('contentType' => 'social', 'socialKind' => 'feed', 'platform' => 'Hacker News')
      expect(payload['markdown']).to include('[A homepage story](https://example.test/homepage)')
      expect(payload['html']).to include('<tr class="athing"', '<td>')
    end
  end

  it 'does not classify a hostname-only lookalike as social' do
    extract_from_url('https://news.ycombinator.com/item?id=102', hacker_news_fixture('hacker_news_lookalike.html')) do |payload|
      expect(payload['contentType']).not_to eq('social')
      expect(payload['platform']).to be_nil
    end
  end

  it 'does not classify a generic item table on another host as social' do
    extract_from_url('https://example.test/', hacker_news_fixture('hacker_news_generic_table.html')) do |payload|
      expect(payload['contentType']).not_to eq('social')
      expect(payload['platform']).to be_nil
    end
  end

  it 'extracts unknown-host discussions with linked authors, code, nested replies and deleted markers' do
    extract_from_url('https://forum.example.test/discussion/42', hacker_news_fixture('table_social_unknown_thread.html')) do |payload|
      expect(payload).to include('contentType' => 'social', 'socialKind' => 'thread', 'platform' => 'Atlas Forum',
                                 'handle' => 'mira', 'score' => 73, 'replyCount' => 2)
      expect(payload['markdown']).to include('Source text retains `small code`',
                                             '[reference link](https://docs.example.test/guide)',
                                             '[a source link](https://reply.example.test/one)',
                                             '#### Pia (2 hours ago)', 'puts :kept', 'Deleted comment', '[deleted]')
      expect(payload['html']).to include('First reply', 'Nested response')
    end
  end

  it 'retains all unknown-host feed records and source community metadata in order' do
    extract_from_url('https://commons.example.test/front', hacker_news_fixture('table_social_unknown_feed.html')) do |payload|
      expect(payload).to include('contentType' => 'social', 'socialKind' => 'feed', 'platform' => 'Example Commons',
                                 'community' => 'Community front page')
      positions = %w[First Second Third].map { |word| payload['markdown'].index("#{word} community item") }
      expect(positions).to all(be_a(Integer))
      expect(positions).to eq(positions.sort)
      expect(payload['markdown']).to include('31 points', '22 points', '9 points', '4 replies', '3 replies', '1 replies')
    end
  end

  it 'retains visible extra cells on directly dated feed rows without exposing hidden content' do
    rows = (1..3).map do |number|
      "<tr><td>Prefix #{number}</td><td>Before <a href='/item/#{number}'>Item #{number}</a> after</td>" \
        "<td>Published <time datetime='2026-10-08'>Today</time> updated</td>" \
        "<td>Summary #{number} <span hidden>Private #{number}</span></td></tr>"
    end.join
    html = "<html><head><title>Recent items</title></head><body><table>#{rows}</table></body></html>"
    with_url_page('https://forum.example.test/front', html) do |page|
      source = page.evaluate('document.body.outerHTML')
      payload = FetchUtil::Extractor.new(reader_mode: true).extract(page)
      expect(payload).to include('contentType' => 'social', 'socialKind' => 'feed')
      (1..3).each do |number|
        values = ["Prefix #{number}", 'Before', "Item #{number}", 'after', 'Published', 'Today', 'updated',
                  "Summary #{number}"]
        row = payload['markdown'].lines.find { |line| line.include?("Item #{number}") }
        expect(row).not_to be_nil
        positions = values.map { |value| row.index(value) }
        expect(positions).to all(be_a(Integer))
        expect(positions).to eq(positions.sort)
        expect(row).to include("[Item #{number}](https://forum.example.test/item/#{number})")
        expect(payload['markdown']).not_to include("Private #{number}")
      end
      expect(page.evaluate('document.body.outerHTML')).to eq(source)
    end
  end

  it 'retains accessible titles and machine-readable dates on directly dated feed rows' do
    rows = (1..3).map do |number|
      "<tr><td><a href='/item/#{number}' aria-label='Item #{number}'></a></td>" \
        "<td><time datetime='2026-10-0#{number}'></time></td><td>Summary #{number}</td></tr>"
    end.join
    html = "<html><head><title>Recent items</title></head><body><table>#{rows}</table></body></html>"
    extract_from_url('https://forum.example.test/front', html) do |payload|
      expect(payload).to include('contentType' => 'social', 'socialKind' => 'feed')
      (1..3).each do |number|
        expect(payload['markdown']).to include("[Item #{number}](https://forum.example.test/item/#{number})",
                                               "2026-10-0#{number}", "Summary #{number}")
      end
    end
  end

  it 'recognizes accessible titles when their anchors contain only whitespace' do
    rows = (1..3).map do |number|
      "<tr><td><a href='/item/#{number}' aria-label='Item #{number}'>  </a></td>" \
        "<td><time datetime='2026-10-0#{number}'></time></td><td>Summary #{number}</td></tr>"
    end.join
    html = "<html><head><title>Recent items</title></head><body><table>#{rows}</table></body></html>"
    with_url_page('https://forum.example.test/front', html) do |page|
      before = page.evaluate('document.body.outerHTML')
      payload = FetchUtil::Extractor.new(reader_mode: true).extract(page)
      expect(payload).to include('contentType' => 'social', 'socialKind' => 'feed')
      (1..3).each do |number|
        expect(payload['markdown']).to include("[Item #{number}](https://forum.example.test/item/#{number})",
                                               "2026-10-0#{number}", "Summary #{number}")
      end
      expect(page.evaluate('document.body.outerHTML')).to eq(before)
    end
  end

  it 'recognizes machine-readable dates when their time elements contain only whitespace' do
    rows = (1..3).map do |number|
      "<tr><td><a href='/item/#{number}'>Item #{number}</a></td>" \
        "<td><time datetime='2026-10-0#{number}'>  </time></td><td>Summary #{number}</td></tr>"
    end.join
    html = "<html><head><title>Recent items</title></head><body><table>#{rows}</table></body></html>"
    with_url_page('https://forum.example.test/front', html) do |page|
      before = page.evaluate('document.body.outerHTML')
      payload = FetchUtil::Extractor.new(reader_mode: true).extract(page)
      expect(payload).to include('contentType' => 'social', 'socialKind' => 'feed')
      (1..3).each do |number|
        expect(payload['markdown']).to include("[Item #{number}](https://forum.example.test/item/#{number})",
                                               "2026-10-0#{number}", "Summary #{number}")
      end
      expect(page.evaluate('document.body.outerHTML')).to eq(before)
    end
  end

  it 'keeps multiline dated row content within its feed item' do
    rows = (1..3).map do |number|
      "<tr><td><a href='/item/#{number}'>Item #{number}</a></td>" \
        "<td><time datetime='2026-10-0#{number}'></time></td>" \
        "<td><p>First paragraph #{number}</p><p>Second paragraph #{number}</p>" \
        "<pre><code>sample_#{number}()\n  nested_#{number}()\n[literal](javascript:example)</code></pre></td></tr>"
    end.join
    html = "<html><head><title>Recent items</title></head><body><table>#{rows}</table></body></html>"
    extract_from_url('https://forum.example.test/front', html) do |payload|
      expect(payload).to include('contentType' => 'social', 'socialKind' => 'feed')
      (1..3).each do |number|
        expect(payload['markdown']).to match(
          /- \[Item #{number}\].*?First paragraph #{number}\n(?:[ \t]*\n)? {4,}Second paragraph #{number}/m
        )
        expect(payload['markdown']).to match(
          / {4,}```\n {4,}sample_#{number}\(\)\n {6,}nested_#{number}\(\)\n {4,}\[literal\]\(javascript:example\)\n {4,}```/
        )
      end
    end
  end

  it 'keeps scoreless job rows and zero-score dead records on an unrelated host' do
    extract_from_url('https://commons.example.test/jobs', hacker_news_fixture('table_social_jobs_and_dead.html')) do |payload|
      expect(payload).to include('contentType' => 'social', 'socialKind' => 'feed', 'platform' => 'Example Commons',
                                 'community' => 'Community jobs')
      labels = ['Field Engineer', 'Senior Researcher', '\\[dead\\] Research assistant']
      positions = labels.map { |label| payload['markdown'].index(label) }
      expect(positions).to all(be_a(Integer))
      expect(positions).to eq(positions.sort)
      expect(payload['markdown']).to include('by lee', '0 points', '4 hours ago')
      expect(payload['markdown']).not_to include('null points', 'by null')
    end
  end

  it 'preserves story bodies and comments inside nested layout tables' do
    extract_from_url('https://forum.example.test/discussion/7', hacker_news_fixture('table_social_nested_layout.html')) do |payload|
      expect(payload).to include('contentType' => 'social', 'socialKind' => 'thread', 'handle' => 'mira', 'replyCount' => 1)
      expect(payload['markdown']).to include('shares its table', '`source_code`',
                                             '[supporting reference](https://docs.example.test/nested)',
                                             'Owned field', 'Research value', '42', 'Noah',
                                             'The nested reply preserves its full source.')
      expect(payload['html']).to include('source_code', 'Research value', 'The nested reply preserves its full source.')
    end
  end

  it 'does not promote hidden tables or authored article tables to social content' do
    %w[table_social_hidden.html table_social_authored_article.html].each do |fixture|
      extract_from_url('https://forum.example.test/', hacker_news_fixture(fixture)) do |payload|
        expect(payload['contentType']).not_to eq('social')
      end
    end
    quoted = hacker_news_fixture('table_social_unknown_feed.html').sub('<table>', '<blockquote><table>').sub('</table>', '</table></blockquote>')
    extract_from_url('https://forum.example.test/analysis', quoted) do |payload|
      expect(payload['contentType']).not_to eq('social')
    end
  end

  it 'retains short story titles beside source-domain links without inventing comments from ordinary rows' do
    html = <<~HTML
      <html><head><title>Source feed | Example Forum</title></head><body><table>
        <tr><td><a href="https://go.example.test/start">Go</a> <a href="/source/go.example.test">(go.example.test)</a></td></tr>
        <tr><td>5 points by <a rel="author">maya</a> <time datetime="2026-10-08">Today</time></td></tr>
        <tr><td><a href="https://r.example.test/start">R</a></td></tr>
        <tr><td>3 votes by <a rel="author">lee</a> <time datetime="2026-10-07">Yesterday</time></td></tr>
      </table></body></html>
    HTML
    extract_from_url('https://forum.example.test/front', html) do |payload|
      expect(payload).to include('contentType' => 'social', 'socialKind' => 'feed', 'replyCount' => nil)
      expect(payload['markdown']).to include('[Go](https://go.example.test/start)', '[R](https://r.example.test/start)')
      expect(payload['html']).to include('/source/go.example.test')
    end
  end

  it 'retains short and image-only comments, nested body tables and every visible reply' do
    rows = (1..75).map do |number|
      body = case number
             when 1 then '<p>OK</p>'
             when 2 then '<p>是</p><div><table><tr><td>Authored cell</td></tr></table></div>'
             when 3 then '<img src="https://media.example.test/reply.png" alt="Source reply image">'
             when 4 then '<span itemprop="text">Reply</span>'
             when 5 then '<p>A dated parent does not require this reply to repeat its timestamp.</p>'
             else "<p>Published reply #{number}</p>"
             end
      time = number == 5 ? '' : "<time datetime='2026-10-08'>1 hour ago</time>"
      "<tr data-depth='#{number == 2 ? 2 : 0}'><td></td><td><a rel='author'>writer#{number}</a>" \
        "#{time}#{body}</td></tr>"
    end.join
    html = "<html><head><title>Discussion | Example Forum</title></head><body><table>#{rows}</table></body></html>"

    extract_from_url('https://forum.example.test/discussion', html) do |payload|
      expect(payload['contentType']).to eq('social')
      expect(payload['markdown']).to include('OK', '是', 'Authored cell', 'https://media.example.test/reply.png',
                                             '##### writer2 (1 hour ago)', "writer4 (1 hour ago)\n\nReply", 'Published reply 75',
                                             "### writer5\n\nA dated parent")
      positions = (1..75).map do |number|
        suffix = number == 5 ? "\n" : ' (1 hour ago)'
        payload['markdown'].index("writer#{number}#{suffix}")
      end
      expect(positions).to all(be_a(Integer))
      expect(positions).to eq(positions.sort)
    end
  end
end
