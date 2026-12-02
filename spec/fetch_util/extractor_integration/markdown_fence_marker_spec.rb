# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Markdown fence marker preservation' do
  include_context 'extractor integration helpers'

  it 'retains authored marker-like text with and without a code block' do
    [false, true].each do |with_code|
      prose = 'The public report contains @@FETCH_UTIL_FENCE_0@@ and @@FETCH_UTIL_FENCE_9@@ as literal identifiers. ' \
              'These identifiers are part of the published material and must remain visible to every reader. '
      code = with_code ? '<pre><code>literal_code()</code></pre>' : ''
      html = "<html><head><title>Public report</title></head><body><main><article>" \
             "<h1>Public report</h1><p>#{prose * 4}</p>#{code}</article></main></body></html>"
      with_url_page('https://report.example.test/article', html) do |page|
        before = page.evaluate('document.body.outerHTML')
        markdown = FetchUtil::Extractor.new(reader_mode: true).extract(page).fetch('markdown')
        expect(markdown.scan('@@FETCH\\_UTIL\\_FENCE\\_0@@').length).to eq(4)
        expect(markdown.scan('@@FETCH\\_UTIL\\_FENCE\\_9@@').length).to eq(4)
        expect(markdown.scan('literal_code()').length).to eq(1) if with_code
        expect(page.evaluate('document.body.outerHTML')).to eq(before)
      end
    end
  end

  it 'restores fenced blocks without consuming authored placeholder-like text' do
    with_url_page('https://report.example.test/article', '<html><body>Report</body></html>') do |page|
      root = File.expand_path('../..', File.dirname(FetchUtil::Extractor.instance_method(:extract).source_location.first))
      paths = File.readlines(File.join(root, 'websieve/manifest.txt'), chomp: true).reject do |line|
        line.empty? || line.start_with?('#')
      end
      source = paths.map { |path| File.read(File.join(root, 'websieve', path)) }.join("\n")
      outro = File.read(File.join(root, 'websieve/99_outro.js'))
      raise 'source-module test boundary changed' unless source.scan(outro).size == 1

      source = source.sub(outro, <<~JS)
        window.__fenceRoundTrip = function(text) {
          var protectedText = protectMarkdownFences(text);
          return restoreMarkdownFences(protectedText.markdown, protectedText);
        };
        })(window);
      JS
      inject_standalone_extractor(page)
      page.add_script_tag(content: source)
      input = "@@FETCH_UTIL_FENCE_0@@ and @@@FETCH_UTIL_FENCE_9@@\n\n```ruby\nliteral_code()\n```\n"
      expect(page.evaluate("window.__fenceRoundTrip(#{input.to_json})")).to eq(input)
    end
  end

  it 'does not collect a named-target marker authored inside a multiline program' do
    with_url_page('https://report.example.test/article', '<html><body>Report</body></html>') do |page|
      root = File.expand_path('../..', File.dirname(FetchUtil::Extractor.instance_method(:extract).source_location.first))
      paths = File.readlines(File.join(root, 'websieve/manifest.txt'), chomp: true).reject do |line|
        line.empty? || line.start_with?('#')
      end
      source = paths.map { |path| File.read(File.join(root, 'websieve', path)) }.join("\n")
      outro = File.read(File.join(root, 'websieve/99_outro.js'))
      raise 'source-module test boundary changed' unless source.scan(outro).size == 1

      source = source.sub(outro, <<~JS)
        window.__namedMarkerProbe = function() {
          var root = document.createElement("div");
          root.innerHTML = '<div>Text <span id="one">1</span> verse</div><p><code>first line\\nFETCHUTILNAMEDTARGET0END\\nlast line</code></p>';
          var collector = [];
          var markdown = convertMarkdownRoot(root, false, true, true, null, false, collector);
          return { markdown: markdown, collector: collector };
        };
        })(window);
      JS
      inject_standalone_extractor(page)
      page.add_script_tag(content: source)
      result = page.evaluate('window.__namedMarkerProbe()')
      expect(result.fetch('markdown')).to include("first line\nFETCHUTILNAMEDTARGET0END\nlast line")
      expect(result.fetch('collector')).to eq([{ 'offset' => 5, 'declaration' => '<a id="one"></a>' }])
    end
  end

  it 'does not replace authored image tokens inside a restored block table' do
    html = <<~HTML
      <html><head><title>Public report</title></head><body><main><article>
        <h1>Public report</h1>
        <p>#{"The complete public report explains the published data and its context. " * 8}</p>
        <table><tr><td colspan="2">FETCHUTILRESPONSIVEIMAGE0END</td></tr></table>
        <img srcset="/image-small.jpg 1x, /image-large.jpg 2x" alt="Published diagram">
      </article></main></body></html>
    HTML
    with_url_page('https://report.example.test/article', html) do |page|
      before = page.evaluate('document.body.outerHTML')
      markdown = FetchUtil::Extractor.new(reader_mode: true).extract(page).fetch('markdown')
      expect(markdown.scan('FETCHUTILRESPONSIVEIMAGE0END').length).to eq(1)
      expect(markdown.scan('Published diagram').length).to eq(1)
      expect(page.evaluate('document.body.outerHTML')).to eq(before)
    end
  end

  it 'retains marker-like text in a multiline literal program beside a responsive image' do
    html = <<~HTML
      <html><head><title>Public report</title></head><body><main><article>
        <h1>Public report</h1>
        <p>#{"The complete public report explains the published data and its context. " * 8}</p>
        <p><code>first line
      FETCHUTILRESPONSIVEIMAGE0END
      last line</code></p>
        <img srcset="/image-small.jpg 1x, /image-large.jpg 2x" alt="Published diagram">
      </article></main></body></html>
    HTML
    with_url_page('https://report.example.test/article', html) do |page|
      before = page.evaluate('document.body.outerHTML')
      markdown = FetchUtil::Extractor.new(reader_mode: true).extract(page).fetch('markdown')
      expect(markdown.scan('FETCHUTILRESPONSIVEIMAGE0END').length).to eq(1)
      expect(markdown.scan('Published diagram').length).to eq(1)
      expect(page.evaluate('document.body.outerHTML')).to eq(before)
    end
  end

  it 'retains literal destination markers inside a program beside a backslash destination' do
    html = <<~HTML
      <html><head><title>Public report</title></head><body><main><article>
        <h1>Public report</h1>
        <p>#{"The complete public report explains the published data and its context. " * 8}</p>
        <p><code>first line
      FETCHUTILLITERALDESTINATION0END
      last line</code></p>
        <p><a href="https://example.test/a\\b">Published reference</a></p>
      </article></main></body></html>
    HTML
    with_url_page('https://report.example.test/article', html) do |page|
      before = page.evaluate('document.body.outerHTML')
      markdown = FetchUtil::Extractor.new(reader_mode: true).extract(page).fetch('markdown')
      expect(markdown.scan('FETCHUTILLITERALDESTINATION0END').length).to eq(1)
      expect(markdown.scan('Published reference').length).to eq(1)
      expect(page.evaluate('document.body.outerHTML')).to eq(before)
    end
  end
end
