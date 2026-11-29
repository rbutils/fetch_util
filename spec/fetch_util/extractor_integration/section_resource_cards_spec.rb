# frozen_string_literal: true

RSpec.describe 'FetchUtil section resource cards' do
  include_context 'extractor integration helpers'

  def section_resource_probe
    root = ENV.fetch('FETCH_UTIL_BOUND_SOURCE_ROOT') { File.expand_path('../../..', __dir__) }
    directory = File.join(root, 'websieve')
    source = File.readlines(File.join(directory, 'manifest.txt'), chomp: true)
                 .reject { |name| name.empty? || name.start_with?('#') }
                 .map { |name| File.read(File.join(directory, name)) }.join("\n")
    raise 'private closure changed' unless source.scan('})(window);').length == 1

    source.sub('})(window);', <<~JS)
      window.sectionResourceProbe = function(mode) {
        var before = document.body.outerHTML;
        var clones = new Map();
        var root = visibleListClone(document.body, null, clones, true);
        var source = document.querySelector('[data-group]');
        if (mode === 'missing-card') clones.delete(source.querySelector('section'));
        if (mode === 'missing-link') clones.delete(source.querySelector('a'));
        if (mode === 'changed-text') clones.get(source.querySelector('p')).textContent = 'Changed';
        if (mode === 'changed-destination') clones.get(source.querySelector('a')).href = '/changed';
        return { count: readabilitySectionResourceCardGroups(root, clones).size,
          unchanged: before === document.body.outerHTML };
      };
      window.headingCardProbe = function(mode) {
        var before = document.body.outerHTML;
        var clones = new Map();
        var root = visibleListClone(document.body, null, clones, true);
        var source = document.querySelector('[data-container]');
        if (mode === 'missing-link') clones.delete(source.querySelector('a'));
        if (mode === 'changed-text') clones.get(source.querySelector('h2')).textContent = 'Changed';
        if (mode === 'changed-destination') clones.get(source.querySelector('a')).href = '/changed';
        return { protected: readabilitySectionHeadingCardContainers(root, clones).has(clones.get(source)),
          unchanged: before === document.body.outerHTML };
      };
      window.resourceOverviewProbe = function(mode) {
        var clones = new Map();
        var root = visibleListClone(document.body, null, clones, true);
        var main = document.querySelector('main');
        var selected = main.cloneNode(true);
        if (mode === 'missing-prose') selected.querySelector('[data-overview]').remove();
        if (mode === 'missing-card-link') selected.querySelector('[data-group] a').remove();
        if (mode === 'missing-image') selected.querySelector('img').remove();
        if (mode === 'missing-inline') selected.querySelector('[data-inline]').remove();
        if (mode === 'missing-duplicate') selected.querySelector('[data-duplicate]').remove();
        if (mode === 'changed-alt') selected.querySelector('img').setAttribute('alt', 'changed');
        if (mode === 'changed-order') selected.insertBefore(selected.lastElementChild, selected.firstElementChild);
        var content = {contentType: 'article', html: selected.innerHTML};
        var candidate = {contentType: 'list', listExtraction: {root: root, sourceClones: clones}};
        var before = document.body.outerHTML;
        return {retained: sourceOwnedResourceOverviewRetained(content, candidate), unchanged: before === document.body.outerHTML};
      };
      })(window);
    JS
  end

  it 'protects mapped visible section heading and card containers only' do
    cards = %w[Alpha Beta].map do |name|
      "<a href=\"/#{name}\"><div><h3>#{name} resource</h3><p>#{name} description</p></div></a>"
    end.join
    container = "<section><div data-container><div><h2>Resources</h2><p>Available editions</p></div>#{cards}</div></section>"
    cases = {
      'valid' => [container, true],
      'missing-link' => [container, false],
      'changed-text' => [container, false],
      'changed-destination' => [container, false],
      'hidden' => [container.sub('<div data-container>', '<div data-container hidden>'), false],
      'navigation' => ["<nav>#{container}</nav>", false],
      'sidebar' => ["<aside>#{container}</aside>", false],
      'unsafe' => [container.sub('/Alpha', 'javascript:void(0)'), false],
      'button' => [container.sub('Available editions</p>', 'Available editions</p><button>Join</button>'), false],
      'only one card' => [container.sub(cards, cards[%r{<a.*?</a>}]), false]
    }
    cases.each do |name, (markup, expected)|
      with_url_page('https://gateway.example/', "<html><body><main>#{markup}</main></body></html>") do |page|
        page.add_script_tag(content: section_resource_probe)
        mode = %w[missing-link changed-text changed-destination].include?(name) ? name : 'valid'
        result = page.evaluate("headingCardProbe(#{mode.inspect})")
        expect(result.fetch('protected')).to eq(expected), name
        expect(result.fetch('unchanged')).to eq(true), name
      end
    end
  end

  it 'retains section headings and linked cards through article extraction' do
    sections = %w[Use Create Grow Know].map do |name|
      cards = %w[First Second Third].map do |card|
        "<a href=\"/#{name}/#{card}\"><div><h3>#{name} #{card}</h3><p>#{card} resources for #{name}.</p></div></a>"
      end.join
      "<section><div><div><div><h2>#{name} project</h2><div>#{name} section description</div></div></div>#{cards}</div></section>"
    end.join
    html = "<html><head><title>Project</title></head><body><article>" \
      "<h1>Project</h1><p>This project provides an open framework for building and managing public websites.</p>" \
      "#{sections}</article><nav><h2>Navigation noise</h2></nav></body></html>"
    with_url_page('https://gateway.example/', html) do |page|
      before = page.evaluate('document.body.outerHTML')
      markdown = extract_payload(page, reader_mode: true).fetch('markdown')
      %w[Use Create Grow Know].each do |name|
        expect(markdown).to include("#{name} project", "#{name} section description")
        %w[First Second Third].each do |card|
          expect(markdown).to include("#{name} #{card}", "https://gateway.example/#{name}/#{card}")
        end
      end
      expect(markdown).not_to include('Navigation noise')
      expect(page.evaluate('document.body.outerHTML')).to eq(before)
    end
  end

  it 'protects a complete source-owned overview but not incomplete or independent material' do
    cards = %w[Docker Source].map do |name|
      "<section><h3>#{name}</h3><p>#{name} edition</p><img src=\"/#{name}.svg\" alt=\"#{name}\"><a href=\"/#{name}\">Get #{name}</a></section>"
    end.join
    group = "<section><h2>Downloads</h2><div data-group>#{cards}</div></section>"
    overview = '<section data-overview><h1>Gateway</h1><p>Manage your devices through the gateway.</p>' \
      '<div data-inline>Extra detail</div><a data-duplicate href="/Docker">Get Docker</a></section>'
    cases = {
      'complete' => ["<main>#{overview}#{group}</main>", true],
      'missing-prose' => ["<main>#{overview}#{group}</main>", false],
      'missing-card-link' => ["<main>#{overview}#{group}</main>", false],
      'missing-image' => ["<main>#{overview}#{group}</main>", false],
      'missing-inline' => ["<main>#{overview}#{group}</main>", false],
      'missing-duplicate' => ["<main>#{overview}#{group}</main>", false],
      'changed-alt' => ["<main>#{overview}#{group}</main>", false],
      'changed-order' => ["<main>#{overview}#{group}</main>", false],
      'independent article' => ["<main>#{overview}#{group}<article><h2>News</h2><p>Story</p></article></main>", false],
      'two mains' => ["<main>#{overview}#{group}</main><main><p>Other</p></main>", false]
    }
    cases.each do |name, (markup, expected)|
      with_url_page('https://gateway.example/', "<html><body>#{markup}</body></html>") do |page|
        page.add_script_tag(content: section_resource_probe)
        result = page.evaluate("resourceOverviewProbe(#{name.inspect})")
        expect(result.fetch('retained')).to eq(expected), name
        expect(result.fetch('unchanged')).to eq(true), name
      end
    end
  end

  it 'requires visible, source-mapped card material and rejects interface or unsafe ownership' do
    card = '<section><h2>Release</h2><p>Edition text</p><a href="/download">Download</a></section>'
    group = "<section><h1>Downloads</h1><div data-group>#{card}#{card}</div></section>"
    cases = {
      'valid' => [group, 1],
      'missing-card' => [group, 0],
      'missing-link' => [group, 0],
      'changed-text' => [group, 0],
      'changed-destination' => [group, 0],
      'hidden card' => [group.sub('<section><h2>Release', '<section hidden><h2>Release'), 0],
      'closed disclosure' => ["<details><summary>More</summary>#{group}</details>", 0],
      'navigation' => ["<nav>#{group}</nav>", 0],
      'sidebar' => ["<aside>#{group}</aside>", 0],
      'unsafe link' => [group.sub('/download', 'javascript:void(0)'), 0],
      'interactive card' => [group.sub('Edition text</p>', 'Edition text</p><button>Subscribe</button>'), 0]
    }
    cases.each do |name, (markup, expected)|
      with_url_page('https://gateway.example/', "<html><body><main>#{markup}</main></body></html>") do |page|
        page.add_script_tag(content: section_resource_probe)
        mode = %w[missing-card missing-link changed-text changed-destination].include?(name) ? name : 'valid'
        result = page.evaluate("sectionResourceProbe(#{mode.inspect})")
        expect(result.fetch('count')).to eq(expected), name
        expect(result.fetch('unchanged')).to eq(true), name
      end
    end
  end

  it 'preserves complete visible resource cards without importing hidden or navigational cards' do
    cards = %w[Docker Snap Source Raspberry].map do |name|
      <<~HTML
        <section><h2>Example Gateway</h2><p>#{name} edition</p>
          <img src="/#{name}.svg" alt="#{name}">
          <a href="/download/#{name}">Download #{name}</a>
          <a href="/docs/#{name}">Documentation #{name}</a></section>
      HTML
    end.join
    html = <<~HTML
      <html><head><title>Gateway</title></head><body>
      <nav><div><section><h2>Navigation card</h2><p>Unrelated navigation</p><a href="/navigation">Navigation link</a></section></div></nav>
      <main><section><h1>Gateway</h1><p>Manage the devices in your home with this open gateway.</p></section>
      <section><h2>Unified interface</h2><p>Monitor and control your devices through a single open interface.</p></section>
      <section><h2>Rules engine</h2><p>Create rules to automate your home using a visual interface.</p></section>
      <section><h2>Floorplan</h2><p>Lay out all devices on a plan to check their status at a glance.</p></section>
      <section><h2>Logging</h2><p>Inspect sensor data over time to find patterns and understand changes.</p></section>
      <section><h2>Extensions</h2><p>Add support for other protocols with independently developed adapters.</p></section>
      <section><h1>Download</h1><div>#{cards}
        <section hidden><h2>Hidden card</h2><p>Hidden edition</p><a href="/hidden">Hidden download</a></section>
      </div></section><section><h1>About</h1><p>Learn more about this public project and its open standards.</p></section></main>
      <aside><p>Unrelated sidebar promotion</p></aside></body></html>
    HTML
    with_url_page('https://gateway.example/', html) do |page|
      before = page.evaluate('document.body.innerHTML')
      [true, false].each do |reader_mode|
        payload = extract_payload(page, reader_mode: reader_mode)
        markdown = payload.fetch('markdown')
        %w[Docker Snap Source Raspberry].each do |name|
          expect(markdown).to include("#{name} edition", "https://gateway.example/download/#{name}",
                                      "https://gateway.example/docs/#{name}")
        end
        expect(markdown).not_to include('Hidden edition', 'Navigation card', 'Unrelated sidebar promotion')
        expect(page.evaluate('document.body.innerHTML')).to eq(before)
      end
    end
  end

  it 'retains independently owned stories and footer facts alongside a resource cohort' do
    cards = %w[Docker Source].map do |name|
      "<section><h3>#{name}</h3><p>#{name} edition</p><a href=\"/#{name}\">Get #{name}</a></section>"
    end.join
    stories = %w[Alpha Beta Gamma Delta].map do |name|
      "<article><h2><a href=\"/stories/#{name}\">#{name} project announcement</a></h2>" \
        "<p>#{name} describes a substantial independently authored project update for readers.</p></article>"
    end.join
    html = <<~HTML
      <html><head><title>Project news</title></head><body><main>
      <section><h1>Project news</h1><p>Updates and resources for our community.</p></section>
      <section><h2>Downloads</h2><div>#{cards}</div></section>
      <section><h2>Latest stories</h2>#{stories}</section>
      <section><h2>Project facts</h2><dl><dt>License</dt><dd>Apache 2.0</dd></dl></section>
      </main><nav><a href="/noise">Navigation noise</a></nav></body></html>
    HTML
    with_url_page('https://gateway.example/', html) do |page|
      [true, false].each do |reader_mode|
        markdown = extract_payload(page, reader_mode: reader_mode).fetch('markdown')
        %w[Docker Source].each { |name| expect(markdown).to include("#{name} edition", "https://gateway.example/#{name}") }
        %w[Alpha Beta Gamma Delta].each do |name|
          expect(markdown).to include("#{name} project announcement", "https://gateway.example/stories/#{name}")
        end
        expect(markdown).to include('Apache 2.0')
        expect(markdown).not_to include('Navigation noise')
      end
    end
  end
end
