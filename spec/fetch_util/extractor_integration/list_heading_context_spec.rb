# frozen_string_literal: true

RSpec.describe 'List section heading context' do
  include_context 'extractor integration helpers'

  def heading_context_source
    root = File.expand_path('../../..', __dir__)
    File.readlines(File.join(root, 'websieve/manifest.txt'), chomp: true).filter_map do |path|
      next if path.empty? || path.start_with?('#')

      source = File.read(File.join(root, 'websieve', path))
      next source unless path == '99_outro.js'

      "global.headingContextList = function() { return listContent(collectMetadata()); };\n#{source}"
    end.join("\n")
  end

  it 'preserves locally owned headings despite header presentation and keeps their records ordered' do
    regions = %w[Morning Evening].map do |label|
      records = (1..3).map do |number|
        "<a class='card' href='/#{label}/#{number}'><h3>#{label} regional investigation #{number}</h3>" \
          '<p>Correspondents explain the evidence and the next steps for local residents.</p></a>'
      end.join
      "<div class='report-section'><div class='section-colored-header'><h2>#{label}</h2></div>#{records}</div>"
    end.join
    html = '<html><head><title>Regional bulletin</title></head><body><h1>Regional bulletin</h1>' \
           '<div>The reporting desk publishes independently verified updates from every part of the region.</div>' \
           "#{regions}" \
           '<nav><div class="section-header"><h2>Navigation services</h2></div>' \
           '<a href="/menu">Complete site menu</a></nav></body></html>'

    with_url_page('https://bulletin.example/', html) do |page|
      inject_standalone_extractor(page)
      page.add_script_tag(content: heading_context_source)
      markdown = page.evaluate('headingContextList().markdown')

      expect(markdown).to include('## Morning', '## Evening')
      expect(markdown.index('## Morning')).to be < markdown.index('/Morning/1')
      expect(markdown.index('/Morning/3')).to be < markdown.index('## Evening')
      expect(markdown.index('## Evening')).to be < markdown.index('/Evening/1')
      expect(markdown).not_to include('Navigation services', 'Complete site menu')
    end

    with_url_page('https://bulletin.example/', html) do |page|
      markdown = FetchUtil::Extractor.new.extract(page).fetch('markdown')
      expect(markdown).to include('## Morning', '## Evening', 'The reporting desk publishes independently verified updates')
      expect(markdown.index('/Morning/3')).to be < markdown.index('## Evening')
      expect(markdown.index('## Evening')).to be < markdown.index('/Evening/1')
    end
  end

  it 'does not preserve an unowned header-like utility wrapper' do
    html = '<html><body><main><h1>Community reports</h1>' \
           '<p>Residents can read the latest verified information from their community.</p></main>' \
           '<div><div class="section-header"><h2>Account shortcuts</h2></div>' \
           '<a href="/account">Manage your account</a></div></body></html>'

    with_url_page('https://bulletin.example/', html) do |page|
      inject_standalone_extractor(page)
      page.add_script_tag(content: heading_context_source)
      expect(page.evaluate('headingContextList().html')).not_to include('Account shortcuts')
    end
  end

  it 'preserves the owning label of named image records without heading tags' do
    html = '<html><body><h1>Community bulletin</h1><section>' \
           '<div class="section-header"><h2>Illustrated reports</h2></div>' \
           '<a class="card" href="/photos/north"><img src="/north.png">Northern district photo report</a>' \
           '<a class="card" href="/photos/south"><img src="/south.png">Southern district photo report</a>' \
           '</section></body></html>'

    with_url_page('https://bulletin.example/', html) do |page|
      inject_standalone_extractor(page)
      page.add_script_tag(content: heading_context_source)
      markdown = page.evaluate('headingContextList().markdown')
      expect(markdown).to include('## Illustrated reports', 'Northern district photo report', 'Southern district photo report')
    end
  end

  it 'preserves short linked category labels and destinations above their selected collection' do
    records = (1..6).map do |number|
      "<a class='card' href='/report/#{number}'><h3>Regional investigation number #{number}</h3>" \
        '<p>Reporters explain the findings and what they mean for local residents.</p></a>'
    end.join
    html = '<html><body><h1>Regional bulletin</h1><main><section><div>' \
           '<h2><a href="/cars">Cars</a> - <a href="/tech">Tech</a> - <a href="/gear">Gear</a></h2>' \
           "</div>#{records}</section>" \
           '<nav><h2><a href="/next">Next</a> - <a href="/back">Back</a></h2></nav>' \
           '</main></body></html>'

    with_url_page('https://bulletin.example/', html) do |page|
      markdown = FetchUtil::Extractor.new.extract(page).fetch('markdown')
      heading = '## [Cars](https://bulletin.example/cars) - [Tech](https://bulletin.example/tech) - ' \
                '[Gear](https://bulletin.example/gear)'
      expect(markdown).to include(heading)
      expect(markdown.index(heading)).to be < markdown.index('/report/1')
      expect(markdown).not_to include('/next)', '/back)')
    end
  end

  it 'does not promote unowned, unsafe or primary-record link groups into section headings' do
    records = (1..6).map do |number|
      "<a class='card' href='/report/#{number}'><h3>Regional investigation number #{number}</h3>" \
        '<p>Reporters explain the evidence and the next steps for local residents.</p></a>'
    end.join
    html = '<html><body><h1>Regional bulletin</h1>' \
           '<div><h2><a href="/a">A</a> / <a href="/b">B</a></h2></div>' \
           '<section><h2><a href="/cars">Cars</a> / <a href="https://user:secret@example.org/">Gear</a></h2>' \
           '<h2><a href="/report/1">Lead</a> / <a href="/tech">Tech</a></h2>' \
           "#{records}</section></body></html>"

    with_url_page('https://bulletin.example/', html) do |page|
      markdown = FetchUtil::Extractor.new.extract(page).fetch('markdown')
      expect(markdown).to include('Regional investigation number 6')
      expect(markdown).not_to include('## [A]', '## [Cars]', '## [Lead]', 'user:secret')
    end
  end

  it 'keeps a section-owned header and destination while removing its navigation controls' do
    records = (1..6).map do |number|
      "<article><a href='/story/#{number}'><img src='/#{number}.jpg'><h3>Local sporting investigation #{number}</h3></a></article>"
    end.join
    html = '<html><body><header><h1>Publisher navigation</h1></header><main><h1>Regional bulletin</h1><section>' \
           '<header><h2><a href="/sport">Sport</a></h2><nav><a href="/menu">Navigation options</a></nav></header>' \
           "#{records}</section></main></body></html>"
    with_url_page('https://bulletin.example/', html) do |page|
      markdown = FetchUtil::Extractor.new.extract(page).fetch('markdown')
      heading = '## [Sport](https://bulletin.example/sport)'
      expect(markdown).to include(heading, 'Local sporting investigation 6')
      expect(markdown.index(heading)).to be < markdown.index('/story/1')
      expect(markdown).not_to include('Publisher navigation', 'Navigation options', '/menu)')
    end
  end

  it 'keeps a div-owned semantic heading with its following article collection' do
    records = (1..6).map do |number|
      "<article><h3><a href='/story/#{number}'>Local investigation number #{number}</a></h3>" \
        '<div>Correspondents explain the evidence for local residents.</div></article>'
    end.join
    html = '<html><head><title>Regional bulletin</title></head><body>' \
           '<header><h1>Publisher navigation</h1></header><main><div class="stories">' \
           '<header><hgroup><h2>From recent reports</h2></hgroup></header>' \
           "<div class='layout'><div class='records'>#{records}</div></div></div></main></body></html>"

    with_url_page('https://bulletin.example/', html) do |page|
      before = page.evaluate('document.body.innerHTML')
      result = FetchUtil::Extractor.new.extract(page)
      expect(result.fetch('html')).to include('From recent reports', 'Local investigation number 6')
      expect(result.fetch('markdown')).to include('From recent reports', 'Local investigation number 6')
      expect(result.fetch('markdown').index('From recent reports')).to be < result.fetch('markdown').index('/story/1')
      expect(result.fetch('markdown')).not_to include('Publisher navigation')
      expect(page.evaluate('document.body.innerHTML')).to eq(before)
    end
  end

  it 'recognizes a short titled article as part of an otherwise proved collection' do
    html = '<html><body><div><header><h2>Recent reports</h2></header><div>' \
           '<article><h3><a href="/one">Tether</a></h3><p>A complete local report.</p></article>' \
           '<article><h3><a href="/two">Second report</a></h3><p>A second local report.</p></article>' \
           '</div></div></body></html>'

    with_url_page('https://bulletin.example/', html) do |page|
      inject_standalone_extractor(page)
      source = heading_context_source.sub(
        'global.headingContextList =',
        'global.headingContextOwned = function(node) { return listOwnedHeadingContainer(node); }; global.headingContextList ='
      )
      page.add_script_tag(content: source)
      expect(page.evaluate('headingContextOwned(document.querySelector("header"))')).to be(true)
    end
  end

  it 'rejects div headers without a following independent, safe article collection' do
    records = (1..2).map do |number|
      "<article><h3><a href='/proof/#{number}'>Investigation number #{number}</a></h3>" \
        '<div>Independent material accompanies each local report.</div></article>'
    end.join
    cases = {
      'precedes' => "<div><div>#{records}</div><header><h2>Preceding articles only</h2></header></div>",
      'extra-branch' => "<div><header><h2>Unrelated site heading</h2></header><div>#{records}</div><div>Other area</div></div>",
      'banner' => "<div><header role='banner'><h2>Site banner heading</h2></header><div>#{records}</div></div>",
      'control' => "<div><header><h2>Control heading</h2><button aria-label='Open'></button></header><div>#{records}</div></div>",
      'hidden' => "<div><header><h2>Hidden article heading</h2></header><div hidden>#{records}</div></div>",
      'unsafe' => "<div><header><h2>Unsafe article heading</h2></header><div>#{records.sub("/proof/2", "javascript:alert(1)")}</div></div>",
      'comments' => "<div class='comments'><header><h2>Discussion heading</h2></header><div>#{records}</div></div>",
      'advert' => "<div class='advertisement'><header><h2>Advertisement heading</h2></header><div>#{records}</div></div>",
      'navigation' => "<nav><div><header><h2>Navigation heading</h2></header><div>#{records}</div></div></nav>",
      'nested' => "<div><header><h2>Nested article heading</h2></header><div><article>#{records}</article></div></div>",
      'untitled' => "<div><header><h2>Empty article heading</h2></header><div>#{records.sub("Investigation number 2", "")}</div></div>",
      'duplicate' => "<div><header><h2>Duplicate destination heading</h2></header><div>#{records.sub("/proof/2", "/proof/1")}</div></div>"
    }
    html = "<html><body>#{cases.map { |name, fragment| "<div id='case-#{name}'>#{fragment}</div>" }.join}</body></html>"

    with_url_page('https://bulletin.example/', html) do |page|
      inject_standalone_extractor(page)
      source = heading_context_source.sub(
        'global.headingContextList =',
        'global.headingContextOwned = function(node) { return listOwnedHeadingContainer(node); }; global.headingContextList ='
      )
      page.add_script_tag(content: source)
      outcomes = page.evaluate(<<~JS)
        Array.from(document.querySelectorAll("[id^='case-']")).map(function(root) {
          return [root.id, headingContextOwned(root.querySelector("header"))];
        })
      JS
      expect(outcomes.to_h).to eq(cases.keys.to_h { |name| ["case-#{name}", false] })
    end
  end
end
