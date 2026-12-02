# frozen_string_literal: true

require 'spec_helper'
require 'support/extractor_integration_helpers'

RSpec.describe 'Short list data descriptions' do
  include_context 'extractor integration helpers'

  it 'retains short linked data rows in order without admitting interface or hidden rows' do
    html = <<~HTML
      <html><head><title>Accounts</title></head><body><main>
      <h1>Accounts</h1>
      <ol>
        <li><p><a href="/income">Income</a> −100.00</p>
          <ol>
            <li><p><button>▾</button> <a href="/income/work">Work</a> −90.00</p>
              <ol><li><p><a href="/income/work/pay">Pay</a> −80.00</p></li></ol>
            </li>
            <li hidden><p><a href="/hidden">Hidden Account</a> −11.00</p></li>
          </ol>
        </li>
        <li><p><a href="/expenses">Expenses</a> 25.00</p></li>
      </ol>
      <nav><ol><li><p><a href="/settings">Settings</a> 42.00</p></li></ol></nav>
      <ol role="menu"><li><p><a href="/control">Control</a> 43.00</p></li></ol>
      </main></body></html>
    HTML
    with_url_page('https://example.test/accounts/', html) do |page|
      before = page.evaluate('document.body.innerHTML')
      markdown = extract(page).fetch('markdown')
      %w[Income Work Pay Expenses].each { |name| expect(markdown).to include(name) }
      %w[−100.00 −90.00 −80.00 25.00].each { |amount| expect(markdown).to include(amount) }
      expect(%w[Income Work Pay Expenses].map { |name| markdown.index(name) }).to eq(
        %w[Income Work Pay Expenses].map { |name| markdown.index(name) }.sort
      )
      expect(markdown).not_to include('Hidden Account', 'Settings', 'Control')
      expect(page.evaluate('document.body.innerHTML')).to eq(before)
    end
  end

  it 'retains nested short data rows when no repeated record is selected' do
    directory = File.expand_path('../../../websieve', __dir__)
    source = File.readlines(File.join(directory, 'manifest.txt'), chomp: true)
                 .reject { |line| line.empty? || line.start_with?('#') }
                 .map { |file| File.read(File.join(directory, file)) }.join("\n")
    probe = "window.shortListProbe = function() { return listDescriptionParts(document.body, [], " \
            "{preserveUnrepresentedText: true}).map(function(part) { return part.markdown; }).join('\\n'); };\n"
    source = source.sub('})(window);', "#{probe}})(window);")
    html = '<html><body><article><ol><li><p><a href="/income">Income</a> −100.00</p><ol>' \
           '<li><p><button>▾</button><a href="/work">Work</a> −90.00</p><ol>' \
           '<li><p><a href="/pay">Pay</a> −80.00</p></li></ol></li>' \
           '<li hidden><p><a href="/hidden">Hidden Account</a> −11.00</p></li>' \
           '</ol></li></ol></article>' \
           '<nav><ol><li><p><a href="/nav">Nav row</a> 45.00</p></li>' \
           '<li><p><a href="/nav2">Nav other</a> 46.00</p></li></ol></nav>' \
           '<ol role="menu"><li><p><a href="/menu">Menu row</a> 47.00</p></li>' \
           '<li><p><a href="/menu2">Menu other</a> 48.00</p></li></ol></body></html>'
    with_url_page('https://example.test/accounts/', html) do |page|
      page.add_script_tag(content: source)
      markdown = page.evaluate('shortListProbe()')
      expect(markdown).to include('Income', '−100.00', 'Work', '−90.00', 'Pay', '−80.00')
      expect(markdown).not_to include('Hidden Account', 'Nav row', 'Nav other', 'Menu row', 'Menu other')
    end
  end
end
