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

end
