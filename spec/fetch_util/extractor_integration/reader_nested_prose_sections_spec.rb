# frozen_string_literal: true

require 'spec_helper'
require 'support/extractor_integration_helpers'
require 'nokogiri'

RSpec.describe 'Source-owned reader nested prose sections', :integration do
  include_context 'extractor integration helpers'

  def nested_prose_page(identifier: 'community-value', following: true, discussion: false, target: nil)
    paragraphs = Array.new(4) do |index|
      "<p>Independent research observation #{index} describes the complete evidence, its documented " \
        "provenance and the limitations readers must understand before drawing conclusions.</p>"
    end.join
    target ||= <<~HTML
      <section id="#{identifier}" class="level2 block"><h2>Community Value</h2>
      <p>A full dataset is of immediate value to the research community as a durable archival snapshot.</p>
      <p>There is potential for a symbiosis between the community and researchers who maintain this collection.
      The authors provide <a href="/reference">an independent reference</a> for this work.</p></section>
    HTML
    following_section = following ? "<section id='methods'><h1>Methods and Results</h1>#{paragraphs}</section>" : ''
    thread = if discussion
               '<div class="comments"><h2>Discussion</h2><article class="comment">' \
                 '<p>Visible reader discussion contributes a specific independent observation about the archive.</p>' \
                 '</article></div>'
             else
               ''
             end
    <<~HTML
      <!doctype html><html><head><title>Archive Research and Its Wider Uses</title></head>
      <body><main><article><h1>Archive Research and Its Wider Uses</h1>#{paragraphs}
      <div id="research-body"><section id="advantages"><h1>Practical Advantages</h1>
      <p>The following sections describe distinct benefits and their relationship to independent research.</p>
      <section id="archive-size"><h2>Archive Size</h2>#{paragraphs}</section>
      <section id="non-photographic"><h2>Non-Photographic Uses</h2>#{paragraphs}</section>
      #{target}</section>#{following_section}</div></article>#{thread}
      <section hidden><h2>Hidden Section</h2><p>Hidden section material must not appear.</p></section>
      <details><summary>Closed material</summary><p>Closed section material must not appear.</p></details>
      <nav><a href="/navigation">Navigation-only reference</a></nav>
      </main></body></html>
    HTML
  end

  def extract_nested_prose(html)
    with_url_page('https://research.publication.example.test/archive/', html) do |page|
      before = page.evaluate('document.body.outerHTML')
      payload = extract(page, reader_mode: true)
      expect(page.evaluate('document.body.outerHTML')).to eq(before)
      yield payload, Nokogiri::HTML5.fragment(payload.fetch('html'))
    end
  end

  def nested_prose_restore_probe_script
    paths = File.read(File.expand_path('../../../websieve/manifest.txt', __dir__)).lines.map(&:strip)
                .reject { |line| line.empty? || line.start_with?('#') }
    source = paths.map { |path| File.read(File.expand_path("../../../websieve/#{path}", __dir__)) }.join("\n")
    boundary = '})(window);'
    expect(source.scan(boundary).length).to eq(1)
    expose = <<~JS
      global.nestedProseRestoreProbe = function(mode) {
        return withComposedDomRead(function() {
          var clone = safeReadableDocumentClone();
          var mappings = new Map();
          pruneHiddenClone(document.documentElement, clone.documentElement, null, null, null, mappings);
          var marker = "nested-prose-provenance";
          var identities = markReadabilitySourceNodeProvenance(clone, mappings, marker);
          var groups = prepareReaderNestedProseSections(clone, mappings, identities);
          if (groups.length !== 1) return { groups: groups.length };
          var group = groups[0];
          var parent = clone.querySelector("#advantages");
          var target = parent.querySelector("#community-value");
          var peer = parent.querySelector("#archive-size");
          if (mode === "altered") peer.querySelectorAll("p").forEach(function(node) { node.remove(); });
          if (mode === "duplicate") parent.querySelector("#non-photographic").appendChild(target.querySelector("p").cloneNode(true));
          target.remove();
          var article = restoreReaderNestedProseSections({ content: clone.body.innerHTML }, groups);
          var result = document.createElement("template");
          result.innerHTML = article.content;
          var identitySources = sourceOwnedReaderParagraphIdentitySources(result.content, mappings, identities, marker);
          var bodyEvidence = sourceOwnedReaderSelectedParagraphs(result.content, mappings, identities, marker);
          var sourceTarget = document.querySelector("#community-value");
          var targetSources = Array.from(sourceTarget.querySelectorAll("p"));
          var mappedTarget = identitySources ? targetSources.filter(function(source) {
            return identitySources.indexOf(source) !== -1;
          }).length : 0;
          var bodyTarget = bodyEvidence ? targetSources.filter(function(source) {
            return bodyEvidence.indexOf(source) !== -1;
          }).length : 0;
          var clean = document.createElement("template");
          clean.innerHTML = stripReadabilitySourceNodeMarkers(article.content, marker, identities);
          return {
            groups: groups.length,
            restored: !!result.content.querySelector("#community-value"),
            authoredMarker: result.content.querySelector("#archive-size").getAttribute("data-fetchutil-reader-nested-prose"),
            privateMarkers: result.content.querySelectorAll("[data-fetchutil-reader-nested-prose-owned]").length,
            mappedTarget: mappedTarget,
            bodyTarget: bodyTarget,
            targetIds: Array.from(result.content.querySelectorAll("#community-value > p")).map(function(node) { return node.id; }),
            cleanIds: Array.from(clean.content.querySelectorAll("#community-value > p")).map(function(node) { return node.id; }),
            cleanSourceMarkers: clean.content.querySelectorAll("[data-fetchutil-reader-source-paragraph]").length
          };
        })({});
      };
    JS
    source.sub(boundary, "#{expose}\n#{boundary}")
  end

  it 'requires retained peer prose and avoids duplicates while preserving authored marker attributes' do
    html = nested_prose_page.sub('id="archive-size"', 'id="archive-size" data-fetchutil-reader-nested-prose="authored"')
    with_url_page('https://research.publication.example.test/archive/', html) do |page|
      before = page.evaluate('document.body.outerHTML')
      page.evaluate(nested_prose_restore_probe_script)
      ordinary = page.evaluate('window.nestedProseRestoreProbe("ordinary")')
      altered = page.evaluate('window.nestedProseRestoreProbe("altered")')
      duplicate = page.evaluate('window.nestedProseRestoreProbe("duplicate")')
      common = { 'groups' => 1, 'authoredMarker' => 'authored', 'privateMarkers' => 0, 'cleanSourceMarkers' => 0 }
      expect(ordinary).to eq(common.merge('restored' => true, 'mappedTarget' => 2, 'bodyTarget' => 2,
                                          'targetIds' => %w[fetchutil-reader-nested-prose-provenance-paragraph-13
                                                            fetchutil-reader-nested-prose-provenance-paragraph-14],
                                          'cleanIds' => ['', '']))
      expect(altered).to eq(common.merge('restored' => false, 'mappedTarget' => 0, 'bodyTarget' => 0,
                                         'targetIds' => [], 'cleanIds' => []))
      expect(duplicate).to eq(common.merge('restored' => false, 'mappedTarget' => 1, 'bodyTarget' => 1,
                                           'targetIds' => [], 'cleanIds' => []))
      expect(page.evaluate('document.body.outerHTML')).to eq(before)
    end
  end

  it 'preserves authored paragraph IDs and cleans collision-safe temporary identities' do
    html = nested_prose_page.sub(
      '<p>A full dataset',
      '<p id="authored-paragraph">A full dataset'
    ).sub(
      '<nav><a href="/navigation">',
      '<div id="fetchutil-reader-nested-prose-provenance-paragraph-14"></div><nav><a href="/navigation">'
    )
    with_url_page('https://research.publication.example.test/archive/', html) do |page|
      before = page.evaluate('document.body.outerHTML')
      page.evaluate(nested_prose_restore_probe_script)
      result = page.evaluate('window.nestedProseRestoreProbe("ordinary")')
      expect(result).to include('restored' => true, 'mappedTarget' => 2, 'bodyTarget' => 2,
                                'targetIds' => %w[authored-paragraph
                                                  fetchutil-reader-nested-prose-provenance-paragraph-14-source],
                                'cleanIds' => ['authored-paragraph', ''], 'cleanSourceMarkers' => 0)
      expect(page.evaluate('document.body.outerHTML')).to eq(before)
    end
  end

  it 'retains an authored final peer and its complete reference through real Reader selection' do
    extract_nested_prose(nested_prose_page) do |payload, html|
      expect(payload.fetch('readerMode')).to be(true)
      parent = html.at_css('section#advantages')
      expect(parent.element_children.select { |node| node.name == 'section' }.map { |section| section['id'] })
        .to eq(%w[archive-size non-photographic community-value])
      section = parent.at_css('section#community-value')
      expected_paragraphs = [
        'A full dataset is of immediate value to the research community as a durable archival snapshot.',
        'There is potential for a symbiosis between the community and researchers who maintain this collection. ' \
          'The authors provide an independent reference for this work.'
      ]
      paragraphs = section.element_children.select { |node| node.name == 'p' }
      actual_paragraphs = paragraphs.map { |node| node.text.gsub(/\s+/, ' ').strip }
      expect(actual_paragraphs).to eq(expected_paragraphs)
      expect(section.at_css('a')['href']).to eq('https://research.publication.example.test/reference')
      expect(payload.fetch('markdown')).to include('Community Value', 'A full dataset is of immediate value',
                                                   'There is potential for a symbiosis',
                                                   'https://research.publication.example.test/reference')
      expect(payload.fetch('markdown')).not_to include('Hidden section material', 'Closed section material')
      expect(html.css('[data-fetchutil-reader-nested-prose]')).to be_empty
    end
  end

  it 'does not duplicate an already selected neutral peer' do
    extract_nested_prose(nested_prose_page(identifier: 'ordinary-value')) do |payload, html|
      expect(payload.fetch('readerMode')).to be(true)
      expect(html.css('#ordinary-value').length).to eq(1)
      expect(payload.fetch('markdown').scan('A full dataset is of immediate value').length).to eq(1)
    end
  end

  it 'retains a linked authored heading beside a textless heading control' do
    target = <<~HTML
      <section id="community-value" class="level2 block">
      <h2><a href="/archive/#community-value">Community Value</a>
      <button type="button" title="Copy section link"><svg><path d="M0 0h1"/></svg></button></h2>
      <p>A full dataset is of immediate value to the research community as a durable archival snapshot.</p>
      <p>There is potential for a symbiosis between the community and researchers who maintain this collection.</p>
      </section>
    HTML
    extract_nested_prose(nested_prose_page(target: target)) do |payload, html|
      expect(payload.fetch('readerMode')).to be(true)
      section = html.at_css('#community-value')
      expect(section.at_css('h2 a')['href']).to eq('https://research.publication.example.test/archive/#community-value')
      expect(section.css('button')).to be_empty
      expect(payload.fetch('markdown')).to include('A full dataset is of immediate value',
                                                   'There is potential for a symbiosis')
    end
  end

  it 'retains visible inline resources without restoring hidden prose' do
    target = <<~HTML
      <section id="community-value"><h2>Community Value</h2>
      <p>A full dataset is of immediate value to the research community as a durable archival snapshot.
      <span hidden>Private hidden material must not be reconstructed.</span>
      The authors provide <a href="/reference"><em>an independent reference</em></a> and
      <a href="mailto:archive@example.test">an archival contact</a>.
      <img src="/diagram.png" alt="A diagram of the archive"></p>
      <p>There is potential for a symbiosis between the community and researchers who maintain this collection.</p>
      </section>
    HTML
    extract_nested_prose(nested_prose_page(target: target)) do |payload, html|
      expect(payload.fetch('readerMode')).to be(true)
      section = html.at_css('#community-value')
      expect(section.at_css('a[href="https://research.publication.example.test/reference"] em').text)
        .to eq('an independent reference')
      expect(section.at_css('a[href="mailto:archive@example.test"]').text).to eq('an archival contact')
      expect(section.at_css('img')['src']).to eq('https://research.publication.example.test/diagram.png')
      expect(section.at_css('img')['alt']).to eq('A diagram of the archive')
      expect(payload.fetch('markdown')).not_to include('Private hidden material')
      expect(section.text).not_to include('Private hidden material')
    end
  end

  it 'declines reconstruction when cleaning removes inline material from a paragraph' do
    target = <<~HTML
      <section id="community-value"><h2>Community Value</h2>
      <p>A full dataset is of immediate value to the research community as a durable archival snapshot.
      <span data-icon="like"><img src="/reaction-like.png" alt="Like reaction">Like</span></p>
      <p>There is potential for a symbiosis between the community and researchers who maintain this collection.</p>
      </section>
    HTML
    extract_nested_prose(nested_prose_page(target: target)) do |payload, html|
      expect(payload.fetch('readerMode')).to be(true)
      expect(html.at_css('#community-value')).to be_nil
      expect(payload.fetch('markdown')).not_to include('A full dataset is of immediate value')
    end
  end

  it 'declines recovery when another source paragraph has the same visible text' do
    repeated = '<p>A full dataset is of immediate value to the research community as a durable archival snapshot.' \
      '<span hidden>Duplicate hidden detail.</span></p>'
    following = "<section id='methods'><h1>Methods and Results</h1>"
    html = nested_prose_page
    expect(html).to include(following)
    html = html.sub(following, "#{following}#{repeated}")
    extract_nested_prose(html) do |payload, output|
      expect(payload.fetch('readerMode')).to be(true)
      expect(output.at_css('#community-value')).to be_nil
      expect(payload.fetch('markdown')).to include('A full dataset is of immediate value')
      expect(payload.fetch('markdown')).not_to include('There is potential for a symbiosis',
                                                       'Duplicate hidden detail')
    end
  end

  it 'does not reconstruct a section with an inert descendant' do
    target = <<~HTML
      <section id="community-value"><h2>Community Value</h2>
      <p>A full dataset is of immediate value to the research community as a durable archival snapshot.
      <span inert>Inactive material must not be reconstructed.</span></p>
      <p>There is potential for a symbiosis between the community and researchers who maintain this collection.</p>
      </section>
    HTML
    extract_nested_prose(nested_prose_page(target: target)) do |payload, html|
      expect(payload.fetch('readerMode')).to be(true)
      expect(html.at_css('#community-value')).to be_nil
      expect(payload.fetch('markdown')).not_to include('Inactive material')
    end
  end

  it 'does not reconstruct prose sections containing controls in their body' do
    target = <<~HTML
      <section id="community-value"><h2>Community Value</h2>
      <p>A full dataset is of immediate value to the research community as a durable archival snapshot.</p>
      <p>There is potential for a symbiosis between the community and researchers who maintain this collection.
      <button>Show additional material</button></p></section>
    HTML
    extract_nested_prose(nested_prose_page(target: target)) do |payload, html|
      expect(payload.fetch('readerMode')).to be(true)
      expect(html.at_css('#community-value')).to be_nil
      expect(payload.fetch('markdown')).not_to include('A full dataset is of immediate value')
    end
  end

  it 'does not reconstruct an authored heading containing a labelled action' do
    target = <<~HTML
      <section id="community-value"><h2>Community Value <button>Open details</button></h2>
      <p>A full dataset is of immediate value to the research community as a durable archival snapshot.</p>
      <p>There is potential for a symbiosis between the community and researchers who maintain this collection.</p>
      </section>
    HTML
    extract_nested_prose(nested_prose_page(target: target)) do |payload, html|
      expect(payload.fetch('readerMode')).to be(true)
      expect(html.at_css('#community-value')).to be_nil
      expect(payload.fetch('markdown')).not_to include('A full dataset is of immediate value')
    end
  end

  it 'does not reconstruct an unbounded last section without a retained following article peer' do
    extract_nested_prose(nested_prose_page(following: false)) do |payload, html|
      expect(payload.fetch('readerMode')).to be(true)
      expect(html.at_css('#community-value')).to be_nil
      expect(payload.fetch('markdown')).not_to include('A full dataset is of immediate value')
    end
  end

  it 'preserves independently visible discussion through the existing fallback path' do
    extract_nested_prose(nested_prose_page(discussion: true)) do |payload, _html|
      expect(payload.fetch('markdown')).to include('Visible reader discussion contributes')
      expect(payload.fetch('markdown')).to include('A full dataset is of immediate value')
    end
  end

  it 'does not restore a discussion thread as an authored prose section' do
    target = <<~HTML
      <section id="community-value" class="comment-thread"><h2>Reader comments</h2>
      <p>One reader offers an independent response to this article and its published evidence.</p>
      <p>Another reader adds a separate response concerning the methods and their interpretation.</p></section>
    HTML
    extract_nested_prose(nested_prose_page(target: target)) do |payload, html|
      expect(html.css('#community-value').length).to be <= 1
      expect(payload.fetch('markdown').scan('One reader offers an independent response').length).to be <= 1
    end
  end
end
