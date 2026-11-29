# frozen_string_literal: true

require 'spec_helper'
require 'support/extractor_integration_helpers'

RSpec.describe 'Authored documentation indexes' do
  include_context 'extractor integration helpers'

  it 'retains an in-content cross-page index without retaining navigation or hidden entries' do
    html = <<~HTML
      <html><head><title>Published guide</title><meta name="generator" content="Sphinx"></head><body>
        <div class="document"><div class="section" role="main">
          <h1>Published guide</h1>
          <p>This guide describes the full collection of published documentation.</p>
          <section><h2>Table of Contents</h2><div class="toctree-wrapper">
            <ul>
              <li><a href="first.html">First guide</a></li>
              <li><a href="second.html">Second guide</a></li>
              <li><a href="third.html">Third guide</a></li>
              <li hidden><a href="hidden.html">Hidden guide</a></li>
            </ul>
          </div></section>
          <nav><div class="toctree-wrapper"><a href="nav-one.html">Navigation one</a>
            <a href="nav-two.html">Navigation two</a><a href="nav-three.html">Navigation three</a></div></nav>
        </div></div>
      </body></html>
    HTML
    with_url_page('https://docs.publication.example.test/reference/', html) do |page|
      before = page.evaluate('document.body.innerHTML')
      payload = extract(page)
      expect(page.evaluate('document.body.innerHTML')).to eq(before)
      [payload.fetch('html'), payload.fetch('markdown')].each do |content|
        expect(content).to include('Table of Contents', 'First guide', 'Second guide', 'Third guide')
        %w[first second third].each do |name|
          expect(content).to include("https://docs.publication.example.test/reference/#{name}.html")
        end
        expect(content).not_to include('hidden.html', 'nav-one.html', 'nav-two.html', 'nav-three.html')
      end
    end
  end

  it 'does not preserve same-page or sidebar navigation as an authored index' do
    html = <<~HTML
      <html><head><title>Published guide</title><meta name="generator" content="Sphinx"></head><body>
        <div class="document"><div class="section" role="main">
          <h1>Published guide</h1>
          <p>This guide provides complete publication instructions and explanatory context.</p>
          <section><h2>Table of Contents</h2><div class="toctree-wrapper">
            <ul><li><a href="#one">Internal one</a></li><li><a href="#two">Internal two</a></li>
              <li><a href="#three">Internal three</a></li></ul>
          </div></section>
          <aside><section><h2>Contents</h2><div class="toctree-wrapper"><ul>
            <li><a href="aside-one.html">Aside one</a></li><li><a href="aside-two.html">Aside two</a></li>
            <li><a href="aside-three.html">Aside three</a></li></ul></div></section></aside>
          <section hidden><h2>Contents</h2><div class="toctree-wrapper"><ul>
            <li><a href="hidden-one.html">Hidden one</a></li><li><a href="hidden-two.html">Hidden two</a></li>
            <li><a href="hidden-three.html">Hidden three</a></li></ul></div></section>
          <p>Published instructions continue after the navigation.</p>
        </div></div>
      </body></html>
    HTML
    with_url_page('https://docs.publication.example.test/reference/', html) do |page|
      payload = extract(page)
      [payload.fetch('html'), payload.fetch('markdown')].each do |content|
        expect(content).to include('Published instructions continue')
        expect(content).not_to include('Internal one', 'Aside one', 'Hidden one')
      end
    end
  end
end
