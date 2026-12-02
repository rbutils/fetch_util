# frozen_string_literal: true

require 'spec_helper'
require 'support/extractor_integration_helpers'

RSpec.describe 'Headerless record tables' do
  include_context 'extractor integration helpers'

  it 'retains short titles and descriptions in source order without changing the source' do
    records = [
      ['Echo Test', 'A simple echo demo with bitrate controls.'],
      ['Streaming', 'Live and on-demand media streams.'],
      ['Video Call', 'A video call using the server.'],
      ['SIP Gateway', 'Register and receive SIP calls.'],
      ['Video Room', 'Join a room with multiple participants.'],
      ['Audio Bridge', 'Mix audio from multiple participants.'],
      ['Video Room (multistream)', 'Receive multiple streams on one connection.'],
      ['End-to-end Encryption', 'Encrypt media before transmission.'],
      ['Multichannel Opus (surround)', 'Support multichannel audio.'],
      ['Web Audio Processing', 'Process audio before sending it.'],
      ['Virtual Background', 'Add a virtual background to video.']
    ]
    rows = records.each_with_index.map do |(title, description), index|
      %(<tr><td><a href="/demo#{index}">#{title}</a></td><td>#{description}</td></tr>)
    end.join
    html = '<html><head><title>Demo tests</title></head><body><main><h1>Demo tests</h1><table>' \
           "<tr><td colspan=\"2\"><h3>Plugin demos</h3></td></tr>#{rows}</table></main></body></html>"
    with_url_page('https://example.test/demos/', html) do |page|
      before = page.evaluate('document.body.innerHTML')
      markdown = extract(page).fetch('markdown')
      records.each { |title, description| expect(markdown).to include(title, description) }
      expect(records.map { |title, _| markdown.index(title) }).to eq(records.map { |title, _| markdown.index(title) }.sort)
      expect(page.evaluate('document.body.innerHTML')).to eq(before)
    end
  end

  it 'does not classify navigation, layout, hidden links, controls or duplicate destinations as record tables' do
    directory = File.expand_path('../../../websieve', __dir__)
    source = File.readlines(File.join(directory, 'manifest.txt'), chomp: true)
                 .reject { |line| line.empty? || line.start_with?('#') }
                 .map { |file| File.read(File.join(directory, file)) }.join("\n")
    source = source.sub('})(window);', "window.recordTableProbe = function() { return headerlessDescriptiveRecordTable(document.querySelector('table')); };\n})(window);")
    rows = (1..3).map { |i| %(<tr><td><a href="/demo#{i}">Demo #{i}</a></td><td>Useful explanatory description #{i}.</td></tr>) }.join
    with_url_page('https://example.test/demos/', "<html><body><main><table>#{rows}</table></main></body></html>") do |page|
      page.add_script_tag(content: source)
      expect(page.evaluate('recordTableProbe()')).to be(true)
      [
        "document.querySelector('main').outerHTML = '<nav><table>#{rows}</table></nav>'",
        "document.querySelector('tr:nth-child(2) td:nth-child(2)').innerHTML = '<a href=\"/other\">Other</a>'",
        "document.querySelector('tr:nth-child(2) a').style.display = 'none'",
        "document.querySelector('tr:nth-child(2) a').textContent = 'Login'",
        "document.querySelector('tr:nth-child(2) a').href = '/demo1'",
        "document.querySelector('tr:nth-child(2) td:nth-child(2)').textContent = 'x'"
      ].each do |mutation|
        page.evaluate("document.body.innerHTML = #{"<main><table>#{rows}</table></main>".to_json}")
        page.evaluate(mutation)
        expect(page.evaluate('recordTableProbe()')).to be(false)
      end
    end
  end
end
