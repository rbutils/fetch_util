# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Homepage collection article headings' do
  include_context 'extractor integration helpers'

  def collection_article_probe
    root = File.expand_path('../../..', __dir__)
    directory = File.join(root, 'websieve')
    source = File.readlines(File.join(directory, 'manifest.txt'), chomp: true)
                 .reject { |name| name.empty? || name.start_with?('#') }
                 .map { |name| File.read(File.join(directory, name)) }.join("\n")
    raise 'private closure changed' unless source.scan('})(window);').length == 1

    source.sub('})(window);', <<~JS)
      window.collectionArticleProbe = function() {
        var root = document.querySelector('main');
        var before = document.body.outerHTML;
        var items = Array.from(root.querySelectorAll('[data-selected]')).map(function(link) {
          return { text: link.textContent, url: link.href,
            sourceNode: link, card: link.closest('[data-card]') };
        });
        var parts = homepageLeadContextDescriptions({ root: root, items: items });
        return {
          descriptions: parts.map(function(part) { return part.markdown; }),
          markdown: sectionedListMarkdownWithDescriptions({
            regions: [{ node: root, label: '', cards: items }]
          }, parts),
          unchanged: before === document.body.outerHTML
        };
      };
      })(window);
    JS
  end

  it 'retains page-owned section headings in physical order but excludes record and interface headings' do
    html = <<~HTML
      <html><body><main><article>
        <h2>Upcoming exhibitions</h2>
        <article data-card><h3>First local title</h3><a data-selected href="/one">First exhibition</a></article>
        <h2>Explore the collection</h2>
        <article data-card><h3>Second local title</h3><a data-selected href="/two">Second exhibition</a></article>
        <nav><h2>Navigation heading</h2></nav>
        <div hidden><h2>Hidden heading</h2></div>
        <details><summary>More</summary><h2>Closed heading</h2></details>
      </article></main></body></html>
    HTML
    with_url_page('https://museum.example.test/', html) do |page|
      inject_standalone_extractor(page)
      page.add_script_tag(content: collection_article_probe)
      result = page.evaluate('collectionArticleProbe()')
      expect(result.fetch('descriptions')).to eq(['## Upcoming exhibitions', '## Explore the collection'])
      expect(result.fetch('markdown')).to match(
        /Upcoming exhibitions.*First exhibition.*Explore the collection.*Second exhibition/m
      )
      expect(result.fetch('unchanged')).to eq(true)
    end
  end

  it 'requires independent visible selected records and a main-owned page article' do
    first = '<div data-card><a data-selected href="/one">First record</a></div>'
    second = '<div data-card><a data-selected href="/two">Second record</a></div>'
    title = '<h2>Collection title</h2>'
    cases = {
      'one selected card' => "<article>#{title}#{first}</article>",
      'nested cards' => "<article>#{title}#{first.sub("</div>", "#{second}</div>")}</article>",
      'hidden card' => "<article>#{title}#{first}#{second.sub("<div ", "<div hidden ")}</article>",
      'closed card' => "<article>#{title}#{first}<details><summary>More</summary>#{second}</details></article>",
      'interface card' => "<article>#{title}#{first}<nav>#{second}</nav></article>",
      'interface-wrapped link' => "<article>#{title}#{first}#{second.sub("<a ", "<nav><a ").sub("</a>", "</a></nav>")}</article>",
      'inert link' => "<article>#{title}#{first}#{second.sub("<a ", "<a inert ")}</article>",
      'disabled card' => "<article>#{title}#{first}#{second.sub("<div ", "<div aria-disabled='true' ")}</article>",
      'toolbar card' => "<article>#{title}#{first}<div role='toolbar'>#{second}</div></article>",
      'unsafe card' => "<article>#{title}#{first}#{second.sub("/two", "javascript:void(0)")}</article>",
      'nested page article' => "<article><article>#{title}#{first}#{second}</article></article>",
      'article as selected card' => "<article data-card>#{title}<a data-selected href='/one'>First record</a>" \
                                    "#{second}#{second.sub("/two", "/three")}</article>"
    }
    with_url_page('https://museum.example.test/', '<html><body><main></main></body></html>') do |page|
      inject_standalone_extractor(page)
      page.add_script_tag(content: collection_article_probe)
      cases.each do |name, fragment|
        result = page.evaluate_func(<<~JS, fragment)
          fragment => {
            document.querySelector('main').innerHTML = fragment;
            return collectionArticleProbe();
          }
        JS
        expect(result.fetch('descriptions')).not_to include('## Collection title'), name
        expect(result.fetch('unchanged')).to eq(true), name
      end
    end
  end
end
