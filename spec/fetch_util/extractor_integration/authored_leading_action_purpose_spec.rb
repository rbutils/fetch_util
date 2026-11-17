# frozen_string_literal: true

require 'spec_helper'
require 'nokogiri'
require 'support/extractor_integration_helpers'

RSpec.describe 'Authored leading action purpose references' do
  include_context 'extractor integration helpers'

  def purpose_reference_guard_source
    root = File.expand_path('../../..', __dir__)
    paths = File.readlines(File.join(root, 'websieve/manifest.txt'), chomp: true)
                .reject { |line| line.empty? || line.start_with?('#') }
    source = paths.map { |path| File.read(File.join(root, 'websieve', path)) }.join("\n")
    source.sub('})(window);', <<~JAVASCRIPT)
      global.purposeReferenceCases = function() {
        return Array.from(document.querySelectorAll('[data-case]')).map(function(node) {
          return [node.getAttribute('data-case'), authoredInlineActionReference(node)];
        });
      };
      })(window);
    JAVASCRIPT
  end

  [true, false].each do |reader_mode|
    it "retains independent leading links and their prose with reader mode #{reader_mode}" do
      html = <<~HTML
        <html><head><title>Community resources</title></head><body><main><article>
        <h1>Community resources</h1>
        <p>The community publishes independent resources that explain how its archive and public programmes operate.</p>
        <ul>
          <li><a href="/membership"><strong>Become a member</strong></a>&nbsp;to support Fedora</li>
          <li><span><a href="/membership">Become a member</a></span> to support the community archive</li>
          <li><a href="/updates">Subscribe</a> to receive independent publication updates</li>
        </ul>
        <p>The remaining documentation describes the archive and its independently maintained public collections.</p>
        </article></main></body></html>
      HTML

      with_url_page('https://resources.example.test/community/', html) do |page|
        before = page.evaluate('document.body.innerHTML')
        payload = extract(page, reader_mode: reader_mode)
        document = Nokogiri::HTML5(payload.fetch('html'))
        links = document.css('li a[href]').map { |link| [link.text.strip, link['href']] }
        membership = 'https://resources.example.test/membership'
        updates = 'https://resources.example.test/updates'
        expect(links).to eq([
                              ['Become a member', membership],
                              ['Become a member', membership],
                              ['Subscribe', updates]
                            ])
        markdown = payload.fetch('markdown')
        expect(markdown.scan("(#{membership})").length).to eq(2)
        expect(markdown).to include("(#{updates})", 'to support Fedora', 'to support the community archive',
                                    'to receive independent publication updates', 'remaining documentation')
        expect(page.evaluate('document.body.innerHTML')).to eq(before)
      end
    end
  end

  it 'requires an actual unlinked purpose and continues to reject interface and hidden links' do
    html = <<~HTML
      <html><body><main><article><ul>
        <li><a href="/resource" data-case="purpose">Become a member</a>&nbsp;to support the archive</li>
        <li><span><a href="/nested" data-case="nested"><strong>Subscribe</strong></a></span> to receive updates</li>
        <li><a href="/separated" data-case="separated">edit</a> - A described resource</li>
        <li>Learn to <a href="/inline" data-case="inline">share</a> the public record</li>
        <li><a href="/alone" data-case="alone">Become a member</a></li>
        <li><a href="/unrelated" data-case="unrelated">Become a member</a> now</li>
        <li><a href="/other-link" data-case="other-link">Become a member</a><a href="/other"> to support the archive</a></li>
        <li><a href="/hidden-purpose" data-case="hidden-purpose">Become a member</a><span hidden> to support the archive</span></li>
        <li><a href="/button" role="button" data-case="button">Become a member</a> to support the archive</li>
        <li><a href="/disclosure" aria-controls="panel" data-case="disclosure">Become a member</a> to support the archive</li>
        <li><a href="/download" download data-case="download">Become a member</a> to support the archive</li>
        <li><a href="javascript:action()" data-case="unsafe">Become a member</a> to support the archive</li>
        <li hidden><a href="/hidden" data-case="hidden">Become a member</a> to support the archive</li>
      </ul>
      <nav><ul><li><a href="/nav" data-case="nav">Become a member</a> to support the archive</li></ul></nav>
      <div role="toolbar"><ul><li><a href="/toolbar" data-case="toolbar">Become a member</a> to support the archive</li></ul></div>
      <details><summary>More</summary><ul><li><a href="/closed" data-case="closed">Become a member</a> to support the archive</li></ul></details>
      </article></main></body></html>
    HTML

    with_url_page('https://resources.example.test/actions/', html) do |page|
      before = page.evaluate('document.body.innerHTML')
      page.add_script_tag(content: purpose_reference_guard_source)
      result = page.evaluate('purposeReferenceCases()').to_h
      expect(result.select { |_name, accepted| accepted }.keys).to eq(%w[purpose nested separated inline])
      expect(result.length).to eq(16)
      expect(page.evaluate('document.body.innerHTML')).to eq(before)
    end
  end
end
