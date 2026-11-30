# frozen_string_literal: true

require 'spec_helper'
require 'support/extractor_integration_helpers'

RSpec.describe 'List disclosure labels' do
  include_context 'extractor integration helpers'

  def disclosure_labels_probe_script
    directory = File.expand_path('../../../websieve', __dir__)
    source = File.readlines(File.join(directory, 'manifest.txt'), chomp: true)
                 .reject { |line| line.empty? || line.start_with?('#') }
                 .map { |file| File.read(File.join(directory, file)) }.join("\n")
    source.sub('})(window);', <<~JS)
      window.disclosureLabelsProbe = function() {
        var root = document.querySelector('main');
        return listDescriptionParts(root, [], {includeDisclosureLabels: true}).map(function(part) {
          return part.markdown;
        });
      };
      })(window);
    JS
  end

  it 'preserves visible first summary labels in order without closed content or unrelated controls' do
    html = <<~HTML
      <main>
        <details><summary>Repeated <strong>question</strong><span hidden>hidden words</span></summary>
          <p>Private answer</p></details>
        <details><summary>Repeated <strong>question</strong></summary><p>Another answer</p></details>
        <details><summary>Read <a href="/help">help</a></summary><p>Third answer</p>
          <summary>Not the first summary</summary></details>
        <details hidden><summary>Hidden question</summary></details>
        <details><summary>Outer question</summary><details><summary>Nested closed question</summary></details></details>
        <nav><details><summary>Navigation question</summary></details></nav>
        <form><details><summary>Form question</summary></details></form>
      </main>
    HTML
    with_url_page('https://example.test/collection', html) do |page|
      page.add_script_tag(content: disclosure_labels_probe_script)
      before = page.evaluate('document.body.innerHTML')
      parts = page.evaluate('disclosureLabelsProbe()')
      expect(parts.length).to eq(4)
      expect(parts[0]).to eq(parts[1])
      expect(parts[0]).to include('Repeated', 'question')
      expect(parts[2]).to include('Read', 'help', '/help')
      expect(parts[3]).to include('Outer question')
      expect(parts.join(' ')).not_to include('hidden words', 'answer', 'Not the first',
                                             'Hidden question', 'Nested closed', 'Navigation', 'Form')
      expect(page.evaluate('document.body.innerHTML')).to eq(before)
    end
  end

  it 'renders visible questions alongside selected records without publishing closed answers' do
    records = (1..8).map do |number|
      %(<li><a href="/resources/#{number}">Resource #{number} for public information</a></li>)
    end.join
    html = <<~HTML
      <html><head><title>Public resources</title></head><body><main>
      <h1>Public resources</h1><p>Explore these useful resources for our community.</p>
      <ul>#{records}</ul><h2>Frequently asked questions</h2>
      <details><summary>How do I use these resources?</summary><p>Closed answer one</p></details>
      <details><summary>Where can I find more help?</summary><p>Closed answer two</p></details>
      </main></body></html>
    HTML
    with_url_page('https://example.test/resources', html) do |page|
      before = page.evaluate('document.body.innerHTML')
      result = extract(page)
      expect(result.fetch('markdown')).to include('Resource 8', 'How do I use these resources?',
                                                  'Where can I find more help?')
      expect(result.fetch('markdown')).not_to include('Closed answer')
      expect(page.evaluate('document.body.innerHTML')).to eq(before)
    end
  end
end
