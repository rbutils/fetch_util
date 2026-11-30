# frozen_string_literal: true

RSpec.describe 'FetchUtil source-owned download groups' do
  include_context 'extractor integration helpers'

  def download_group_probe
    root = ENV.fetch('FETCH_UTIL_BOUND_SOURCE_ROOT') { File.expand_path('../../..', __dir__) }
    directory = File.join(root, 'websieve')
    source = File.readlines(File.join(directory, 'manifest.txt'), chomp: true)
                 .reject { |name| name.empty? || name.start_with?('#') }
                 .map { |name| File.read(File.join(directory, name)) }.join("\n")
    raise 'private closure changed' unless source.scan('})(window);').length == 1

    source.sub('})(window);', <<~JS)
      window.downloadGroupProbe = function(mode) {
        var before = document.body.outerHTML;
        var clones = new Map();
        var root = visibleListClone(document.body, null, clones, true);
        var source = document.querySelector('[data-download-group]');
        var link = source.querySelector('a');
        if (mode === 'missing') clones.delete(link);
        if (mode === 'changed-url') clones.get(link).href = '/changed';
        if (mode === 'changed-text') clones.get(link).querySelector('p').textContent = 'Changed';
        return { protected: readabilitySectionDownloadGroups(root, clones).has(clones.get(source)),
          unchanged: before === document.body.outerHTML };
      };
      })(window);
    JS
  end

  it 'requires complete mapped downloads and rejects interface and unsafe groups' do
    cards = '<a download href="/data/a.csv"><svg aria-hidden="true"><path></path></svg><p>First dataset</p></a>' \
      '<a download href="/data/b.json"><p>Second dataset</p></a>'
    group = "<section><h2>Downloads</h2><div data-download-group>#{cards}</div></section>"
    cases = {
      'valid' => [group, true],
      'missing' => [group, false],
      'changed-url' => [group, false],
      'changed-text' => [group, false],
      'navigation' => ["<nav>#{group}</nav>", false],
      'closed' => ["<details><summary>More</summary>#{group}</details>", false],
      'hidden' => [group.sub('<a download', '<a hidden download'), false],
      'hidden content' => [group.sub('First dataset</p>', 'First dataset</p><span hidden>Secret</span>'), false],
      'unsafe' => [group.sub('/data/a.csv', 'javascript:void(0)'), false],
      'non-download' => [group.sub('<a download', '<a'), false],
      'button' => [group.sub('First dataset</p>', 'First dataset</p><button>Action</button>'), false]
    }
    cases.each do |name, (markup, expected)|
      with_url_page('https://data.example/', "<html><body><main>#{markup}</main></body></html>") do |page|
        page.add_script_tag(content: download_group_probe)
        result = page.evaluate("downloadGroupProbe(#{name.inspect})")
        expect(result.fetch('protected')).to eq(expected), name
        expect(result.fetch('unchanged')).to eq(true), name
      end
    end
  end

  it 'retains visible download cards with their source destinations and descriptions' do
    cards = %w[csv json].map do |format|
      "<a download href=\"/data/catalog.#{format}?version=1&amp;format=#{format}#file\">" \
        "<div><div>#{format.upcase}</div><p>catalog.#{format}. Complete dataset download.</p></div></a>"
    end.join
    sections = %w[Providers Countries].map do |name|
      "<section><div><h2>#{name}</h2><p>Choose a dataset format for these independently researched public records.</p></div>" \
        "<div>#{cards}</div></section>"
    end.join
    html = '<html><head><title>Open data</title></head><body><main><h1>Open data</h1>' \
      '<p>These independent public datasets provide complete information and source references for everyone. ' \
      'Every figure is supported by original research and published sources.</p>' \
      "#{sections}<section><h2>Methodology</h2><p>Our team checks each source and publishes the results " \
      'for independent researchers and members of the public to examine and reuse.</p></section>' \
      '</main></body></html>'
    with_url_page('https://data.example/', html) do |page|
      before = page.evaluate('document.body.outerHTML')
      markdown = extract_payload(page, reader_mode: true).fetch('markdown')
      %w[csv json].each do |format|
        expect(markdown).to include("catalog.#{format}. Complete dataset download.")
        expect(markdown).to include("https://data.example/data/catalog.#{format}?version=1&amp;format=#{format}#file")
      end
      expect(page.evaluate('document.body.outerHTML')).to eq(before)
    end
  end
end
