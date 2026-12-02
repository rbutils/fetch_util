require 'spec_helper'
require 'nokogiri'
require 'open3'

RSpec.describe 'Institutional language markup ownership' do
  include_context 'extractor integration helpers'

  def language_page
    <<~HTML
      <!doctype html><html lang="de"><head>
      <title>Public culture guide</title><meta name="Generator" content="Drupal 11">
      </head><body><main><article><div class="field--name-field-paragraphs">
      <h1>Public culture guide</h1>
      <h2>Regional <span lang="en" class="a11y-language">Highlights</span></h2>
      <p>The independent published guide describes the complete public collection,
      including <span lang="en" class="a11y-language">Community Outreach</span>
      and the resources available to every visitor throughout the year.</p>
      <h3><span lang="en" class="a11y-language">Public</span>
      <span lang="en" class="a11y-language">Program</span> for everyone</h3>
      <p class="language-editorial">This authored language paragraph explains the
      collection and retains its <a href="https://culture.example.test/reference">source reference</a>.</p>
      <div class="language-switcher"><a href="/de/guide" hreflang="de">Deutsch</a>
      <a href="/en/guide" hreflang="en">English</a></div>
      <p><span class="a11y-language" lang="fr" style="display:none">Secret translation</span>
      The final published paragraph contains substantive information about visiting
      the collection and consulting its complete independent reference material.</p>
      <pre><code>&lt;span class="language-example" lang="fr"&gt;Literal example&lt;/span&gt;</code></pre>
      </div></article></main></body></html>
    HTML
  end

  it 'retains complete visible language-marked headings, prose and literal code' do
    with_url_page('https://culture.example.test/guide', language_page) do |page|
      before = page.evaluate('document.body.innerHTML')
      payload = extract_payload(page)
      html = Nokogiri::HTML5.fragment(payload.fetch('html'))

      expect(html.css('h2,h3').map { |node| node.text.gsub(/\s+/, ' ').strip })
        .to include('Regional Highlights', 'Public Program for everyone')
      expect(html.text).to include('Community Outreach', 'This authored language paragraph')
      expect(payload.fetch('markdown')).to include('Regional Highlights', 'Public Program', 'Community Outreach')
      expect(html.css('a[href]').map { |node| node['href'] }).to include('https://culture.example.test/reference')
      expect(html.css('pre').map(&:text)).to include('<span class="language-example" lang="fr">Literal example</span>')
      expect(payload.fetch('markdown')).to include('<span class="language-example" lang="fr">Literal example</span>')
      expect(html.text).not_to include('Secret translation', 'Deutsch', 'English')
      expect(payload.fetch('markdown')).not_to include('Secret translation', 'Deutsch', 'English')
      expect(page.evaluate('document.body.innerHTML')).to eq(before)
    end
  end

  it 'preserves source-owned Drupal display records without retaining embedded widgets' do
    records = 5.times.map do |index|
      <<~HTML
        <div class="views-row"><article><h3><a href="/exhibitions/#{index}">Exhibition #{index}</a></h3>
        <p>Dates for exhibition #{index}, with the independently published visitor information.</p></article></div>
      HTML
    end.join
    collection = <<~HTML
      <section><h2>Exhibitions</h2><div class="views-element-container">
      <div class="view view-display-id-embed_1"><div class="view-content">#{records}</div></div></div></section>
      <div class="view-display-id-embed_2 video-embed"><p>Unrelated embedded widget material</p></div>
      <div class="external-embed"><p>Other embedded widget material</p></div>
      <div class="view-display-id-embed_3"><p>Unowned embedded material</p></div>
      <div class="view view-display-id-embed_4 video-embed"><div class="views-row">
      <p>Embedded widget with display records</p></div></div>
    HTML
    html = language_page.sub('</div></article>', "#{collection}</div></article>")
    with_url_page('https://culture.example.test/guide', html) do |page|
      before = page.evaluate('document.body.innerHTML')
      payload = extract_payload(page)
      document = Nokogiri::HTML5.fragment(payload.fetch('html'))
      expect(document.css('a[href*="/exhibitions/"]').map(&:text)).to eq(5.times.map { |index| "Exhibition #{index}" })
      5.times do |index|
        expect(payload.fetch('markdown')).to include("Exhibition #{index}", "Dates for exhibition #{index}")
      end
      expect(document.text).not_to include('Unrelated embedded widget material', 'Other embedded widget material',
                                           'Unowned embedded material', 'Embedded widget with display records')
      expect(payload.fetch('markdown')).not_to include('Unrelated embedded widget material', 'Other embedded widget material',
                                                       'Unowned embedded material', 'Embedded widget with display records')
      expect(page.evaluate('document.body.innerHTML')).to eq(before)
    end
  end

  it 'retains complete linked-card headings, destinations and prose in lists' do
    cards = 6.times.map do |index|
      <<~HTML
        <li><a href="https://culture.example.test/visit?location[]=#{index}">
        <h3>Resource #{index} <span lang="en" class="a11y-language">Highlights</span></h3>
        <p>Complete independent collection information for resource #{index}, with every published detail retained.</p>
        <div>Collection hall</div>
        </a></li>
      HTML
    end.join
    html = language_page.sub('</div></article>', "<ul>#{cards}</ul></div></article>")
    with_url_page('https://culture.example.test/guide', html) do |page|
      before = page.evaluate('document.body.innerHTML')
      payload = extract_payload(page)
      document = Nokogiri::HTML5.fragment(payload.fetch('html'))
      markdown = payload.fetch('markdown')

      expect(document.css('li > a[href] > h3').length).to eq(6)
      rendered_html, stderr, status = Open3.capture3(
        'python3', '-c',
        "import sys; from markdown_it import MarkdownIt; print(MarkdownIt('commonmark').enable('table').render(sys.stdin.read()), end='')",
        stdin_data: markdown
      )
      expect(status.success?).to be(true), stderr
      rendered = Nokogiri::HTML5.fragment(rendered_html)
      links = rendered.css('a[href]').select { |link| link['href'].start_with?('https://culture.example.test/visit?') }
      expect(links.length).to eq(6)
      items = links.map { |link| link.ancestors('li').first }
      expect(items).not_to include(nil)
      expect(items.uniq.length).to eq(6)
      lists = items.map { |item| item.parent if item.parent&.name == 'ul' && item.ancestors('li').empty? }
      expect(lists).not_to include(nil)
      expect(lists.uniq.length).to eq(1)
      expect(lists.first.element_children.select { |child| child.name == 'li' } & items).to eq(items)
      6.times do |index|
        link = links.fetch(index)
        expect(link['href']).to eq("https://culture.example.test/visit?location[]=#{index}")
        expect(link.at_css('h3').text.gsub(/\s+/, ' ').strip).to eq("Resource #{index} Highlights")
        expect(link.at_css('p').text.strip).to eq(
          "Complete independent collection information for resource #{index}, with every published detail retained."
        )
        expect(link.at_css('div').text.strip).to eq('Collection hall')
      end
      expect(markdown.scan('Collection hall').length).to eq(6)
      expect(markdown).to include('<span class="language-example" lang="fr">Literal example</span>')
      expect(page.evaluate('document.body.innerHTML')).to eq(before)
    end
  end

  def language_navigation_probe
    directory = File.expand_path('../../../websieve', __dir__)
    script = File.readlines(File.join(directory, 'manifest.txt'), chomp: true)
                 .reject { |line| line.empty? || line.start_with?('#') }
                 .map { |line| File.read(File.join(directory, line)) }.join("\n")
    raise 'unexpected extraction boundary' unless script.scan('})(window);').length == 1

    script.sub('})(window);', <<~JS)
      global.languageNavigationProof = function(html) {
        var holder = document.createElement('div');
        holder.innerHTML = html;
        return drupalLanguageNavigation(holder.querySelector('[class*="language"]'));
      };
      })(window);
    JS
  end

  it 'keeps already-cleaned visitor references and standalone images readable' do
    media = <<~HTML
      <a class="button" tabindex="-1" href="https://culture.example.test/tickets?location[]=1"><span>Reserve source tickets</span></a>
      <div>
             <picture>
             <source srcset="https://culture.example.test/collection-large.png" media="(min-width: 1200px)">
             <img src="https://culture.example.test/collection.png" alt="Collection overview">
             </picture>
      </div>
      <pre><code>![Collection overview](https://culture.example.test/collection.png)</code></pre>
    HTML
    html = language_page.sub('</div></article>', "#{media}</div></article>")
    with_url_page('https://culture.example.test/guide', html) do |page|
      before = page.evaluate('document.body.innerHTML')
      payload = extract_payload(page)
      markdown = payload.fetch('markdown')

      expect(markdown).to include('[Reserve source tickets](https://culture.example.test/tickets?location[]=1)')
      expect(markdown).to match(%r{^ {0,3}!\[Collection overview\]\(https://culture\.example\.test/collection\.png\)})
      expect(markdown).to include("```\n![Collection overview](https://culture.example.test/collection.png)\n```")
      expect(markdown).to include('<span class="language-example" lang="fr">Literal example</span>')
      expect(page.evaluate('document.body.innerHTML')).to eq(before)
    end
  end

  it 'requires navigation or complete language choices without authored context' do
    with_url_page('https://culture.example.test/guide', language_page) do |page|
      page.evaluate(language_navigation_probe)
      choices = '<a href="/en/guide" hreflang="en">English</a><a href="/fr/guide" hreflang="fr">French</a>'
      positive = [
        "<div class=language-choices>#{choices}</div>",
        '<nav class=language-menu><a href="/en/guide">English</a></nav>',
        '<select class=language-control><option>English</option><option>French</option></select>'
      ]
      negative = [
        '<span lang=en class=a11y-language>Public program</span>',
        "<p class=language-reference>#{choices}</p>",
        "<div class=language-reference><p>Published information remains authored material.</p>#{choices}</div>",
        "<nav class=language-reference><h2>Published collection</h2>#{choices}</nav>",
        "<div class=language-reference>Independent source explanation.#{choices}</div>",
        '<pre><select class=language-example><option>Literal source</option></select></pre>',
        '<div class=language-reference><a href="/en/guide" hreflang="en">First</a><a href="/en/other" hreflang="en">Second</a></div>'
      ]
      positive.each { |html| expect(page.evaluate('window.languageNavigationProof(arguments[0])', html)).to be(true), html }
      negative.each { |html| expect(page.evaluate('window.languageNavigationProof(arguments[0])', html)).to be(false), html }
    end
  end
end
