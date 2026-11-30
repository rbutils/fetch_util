# frozen_string_literal: true

require 'spec_helper'
require 'support/extractor_integration_helpers'

RSpec.describe 'List table heading' do
  include_context 'extractor integration helpers'

  def heading_probe_script
    directory = File.expand_path('../../../websieve', __dir__)
    source = File.readlines(File.join(directory, 'manifest.txt'), chomp: true)
                 .reject { |line| line.empty? || line.start_with?('#') }
                 .map { |file| File.read(File.join(directory, file)) }.join("\n")
    source.sub('})(window);', <<~JS)
      window.headingProbe = function() {
        var table = document.querySelector('table');
        var result = {html: '<table><tr><td>record</td></tr></table>', textContent: 'record'};
        preserveDirectTableHeading(result, {sourceNode: table, root: table.cloneNode(true)});
        return {html: result.html, markdown: result.sourceOwnedListIntroductionMarkdown};
      };
      })(window);
    JS
  end

  it 'rejects hidden, interactive, separated and ambiguous headings' do
    html = '<body><h1>Index of files</h1><table><tr><td>record</td></tr></table></body>'
    with_url_page('https://example.test/files/', html) do |page|
      page.add_script_tag(content: heading_probe_script)
      expect(page.evaluate('headingProbe().markdown')).to include('Index of files')
      [
        "document.querySelector('h1').style.display = 'none'",
        "document.querySelector('table').style.display = 'none'",
        "document.querySelector('h1').innerHTML = '<a href=\"/\">Index of files</a>'",
        "document.querySelector('h1').innerHTML = 'Index <span style=\"display:none\">hidden</span> of files'",
        "document.querySelector('h1').insertAdjacentHTML('afterend', '<nav>Menu</nav>')",
        "document.querySelector('h1').insertAdjacentHTML('beforebegin', '<h1>Other</h1>')",
        "document.querySelector('h1').insertAdjacentText('afterend', 'other content')"
      ].each do |mutation|
        page.evaluate("document.body.innerHTML = #{html.sub("<body>", "").sub("</body>", "").to_json}")
        page.evaluate(mutation)
        expect(page.evaluate('headingProbe().markdown')).to be_nil
      end
    end
  end

  it 'preserves a direct visible heading without changing the source or table rendering' do
    rows = (1..30).map { |i| %(<tr><td><a href="/file#{i}">file#{i}</a></td><td>2026-01-01</td></tr>) }.join
    html = "<html><head><title>Directory</title></head><body><h1>Index of /files</h1><table>#{rows}</table></body></html>"
    with_url_page('https://example.test/files/', html) do |page|
      before = page.evaluate('document.body.innerHTML')
      result = extract(page)
      expect(result.fetch('markdown')).to include('Index of /files', 'file1', 'file30')
      expect(result.fetch('html')).to include('file30')
      expect(page.evaluate('document.body.innerHTML')).to eq(before)
    end
  end
end
