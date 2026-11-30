# frozen_string_literal: true

require 'spec_helper'
require 'support/extractor_integration_helpers'

RSpec.describe 'Source-owned closed disclosure labels' do
  include_context 'extractor integration helpers'

  it 'retains every visible repeated label without publishing closed panels or unrelated controls' do
    html = <<~HTML
      <html><head><title>Public policies</title><meta name="generator" content="WordPress"></head><body>
      <main><h1>Public policies</h1><div class="entry-content">
      <p>Our public policies guide the decisions and services we provide to the community.</p>
      <div class="records">
        <section><div><button id="a" aria-controls="pa" aria-expanded="false"><p>Food policy</p></button>
          <div id="pa" aria-labelledby="a" style="display:none">Private closed panel one</div></div></section>
        <section><div><button id="b" aria-controls="pb" aria-expanded="false"><p>Tree policy</p></button>
          <div id="pb" aria-labelledby="b" style="display:none">Private closed panel two</div></div></section>
        <section><div><button id="c" aria-controls="pc" aria-expanded="false"><p>Food policy</p></button>
          <div id="pc" aria-labelledby="c" style="display:none">Private closed panel three</div></div></section>
      </div><button aria-expanded="false">Unrelated short action</button>
      <nav><div>
        <section><div><button id="n1" aria-controls="np1" aria-expanded="false">Navigation one</button>
          <div id="np1" aria-labelledby="n1" hidden>Hidden navigation</div></div></section>
        <section><div><button id="n2" aria-controls="np2" aria-expanded="false">Navigation two</button>
          <div id="np2" aria-labelledby="n2" hidden>Hidden navigation</div></div></section>
      </div></nav>
      <p>The community can consult these policies for further information about local services.</p>
      </div></main></body></html>
    HTML
    with_url_page('https://publication.example.test/policies', html) do |page|
      before = page.evaluate('document.body.innerHTML')
      result = extract(page)
      [result.fetch('html'), result.fetch('markdown')].each do |content|
        expect(content.scan('Food policy').length).to eq(2)
        expect(content).to include('Tree policy')
        expect(content).not_to include('Private closed panel', 'Unrelated short action', 'Navigation one', 'Navigation two')
      end
      expect(page.evaluate('document.body.innerHTML')).to eq(before)
    end
  end

  it 'does not treat duplicated panel identities or tab controls as disclosure labels' do
    html = <<~HTML
      <html><head><title>Public policies</title><meta name="generator" content="WordPress"></head><body>
      <main><h1>Public policies</h1><div class="entry-content">
      <p>Our public policies guide the decisions and services we provide to the community.</p>
      <div>
        <section><div><button id="a" aria-controls="same" aria-expanded="false">Duplicate one</button>
          <div id="same" aria-labelledby="a" hidden>Secret one</div></div></section>
        <section><div><button id="b" aria-controls="same" aria-expanded="false">Duplicate two</button>
          <div id="same" aria-labelledby="b" hidden>Secret two</div></div></section>
      </div><div>
        <section><div><button role="tab" id="c" aria-controls="pc" aria-expanded="false">Tab one</button>
          <div id="pc" aria-labelledby="c" hidden>Secret three</div></div></section>
        <section><div><button role="tab" id="d" aria-controls="pd" aria-expanded="false">Tab two</button>
          <div id="pd" aria-labelledby="d" hidden>Secret four</div></div></section>
      </div><p>More detailed public information remains available to the community on this page.</p>
      </div></main></body></html>
    HTML
    with_url_page('https://publication.example.test/policies', html) do |page|
      result = extract(page)
      [result.fetch('html'), result.fetch('markdown')].each do |content|
        expect(content).not_to include('Duplicate one', 'Duplicate two', 'Tab one', 'Tab two', 'Secret')
      end
    end
  end
end
