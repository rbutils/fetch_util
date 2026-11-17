# frozen_string_literal: true

require 'spec_helper'
require 'nokogiri'
require 'support/extractor_integration_helpers'

RSpec.describe 'Heading-owned linked image card sections' do
  include_context 'extractor integration helpers'

  def linked_image_card_source
    root = File.expand_path('../../..', __dir__)
    paths = File.readlines(File.join(root, 'websieve/manifest.txt'), chomp: true)
                .reject { |line| line.empty? || line.start_with?('#') }
    source = paths.map { |path| File.read(File.join(root, 'websieve', path)) }.join("\n")
    source.sub('})(window);', <<~JAVASCRIPT)
      global.linkedImageCardTest = {
        group: linkedImageCardGroup,
        cleanup: stripNavigationLeaks
      };
      })(window);
    JAVASCRIPT
  end

  def linked_image_cards
    %w[JavaScript React Next Shopify WooCommerce Wordpress].each_with_index.map do |name, index|
      path = index < 3 ? '/docs' : "/plugins/#{name.downcase}"
      "<a href='#{path}'><div><img src='/images/#{name.downcase}.svg' alt='#{name}'></div><h5>#{name}</h5></a>"
    end.join
  end

  def linked_image_card_document
    <<~HTML
      <html><head><title>Payment integration</title></head><body>
      <div id="main"><div class="container">
        <h1>Payment integration</h1>
        <p>Learn how independent developers can integrate payments into their own applications.</p>
        <div><h2>Simple integration</h2><h3>Connect your application</h3></div>
        <div id="cards">#{linked_image_cards}</div>
        <p>The complete integration guide describes deployment, verification, and the supported public resources.</p>
      </div></div></body></html>
    HTML
  end

  [true, false].each do |reader_mode|
    it "retains the complete physical cards with reader mode #{reader_mode}" do
      with_url_page('https://payments.example.test/products/payments', linked_image_card_document) do |page|
        before = page.evaluate('document.body.innerHTML')
        payload = extract(page, reader_mode: reader_mode)
        document = Nokogiri::HTML5(payload.fetch('html'))
        cards = document.css('a[href]').filter_map do |link|
          heading = link.at_css('h5')
          image = link.at_css('img')
          [heading.text.strip, link['href'], image['alt']] if heading && image
        end
        origin = 'https://payments.example.test'
        expect(cards).to eq([
                              ['JavaScript', "#{origin}/docs", 'JavaScript'],
                              ['React', "#{origin}/docs", 'React'],
                              ['Next', "#{origin}/docs", 'Next'],
                              ['Shopify', "#{origin}/plugins/shopify", 'Shopify'],
                              ['WooCommerce', "#{origin}/plugins/woocommerce", 'WooCommerce'],
                              ['Wordpress', "#{origin}/plugins/wordpress", 'Wordpress']
                            ])
        markdown = payload.fetch('markdown')
        expect(markdown.scan("(#{origin}/docs)").length).to eq(3)
        %w[JavaScript React Next Shopify WooCommerce Wordpress].each do |name|
          expect(markdown).to include(name)
        end
        expect(markdown).to include('complete integration guide')
        expect(page.evaluate('document.body.innerHTML')).to eq(before)
      end
    end
  end

  it 'proves complete visible cards without accepting navigation, controls, unsafe links or hidden evidence' do
    with_url_page('https://payments.example.test/products/payments', linked_image_card_document) do |page|
      page.add_script_tag(content: linked_image_card_source)
      result = page.evaluate(<<~JAVASCRIPT)
        (() => {
          const container = document.querySelector('#cards').parentElement;
          const original = container.innerHTML;
          const cases = [
            ['complete', () => {}],
            ['navigation', group => group.setAttribute('role', 'navigation')],
            ['navigation-ancestor', group => group.parentElement.setAttribute('role', 'navigation')],
            ['menu-class', group => group.className = 'site-menu'],
            ['unsafe-link', group => group.firstElementChild.setAttribute('href', 'javascript:void(0)')],
            ['credentials', group => group.firstElementChild.setAttribute('href', 'https://user:secret@example.test/docs')],
            ['missing-heading', group => group.querySelector('h5').remove()],
            ['hidden-heading', group => group.querySelector('h5').hidden = true],
            ['hidden-image', group => group.querySelector('img').hidden = true],
            ['unrelated-alt', group => group.querySelector('img').alt = 'Different'],
            ['unsafe-image', group => group.querySelector('img').src = 'javascript:void(0)'],
            ['control', group => group.firstElementChild.setAttribute('role', 'button')],
            ['event-handler', group => group.firstElementChild.setAttribute('onclick', 'return false')],
            ['unlinked-text', group => group.append(' Additional material')],
            ['unlinked-control', group => group.insertAdjacentHTML('beforeend', '<button>More</button>')],
            ['no-section-heading', group => group.previousElementSibling.remove()],
            ['linked-section-heading', group => group.previousElementSibling.innerHTML = '<h2><a href="/other">Other</a></h2>'],
            ['navigation-section-heading', group => group.previousElementSibling.innerHTML = '<nav><h2>Navigation</h2></nav>'],
            ['interactive-section-heading', group => group.previousElementSibling.innerHTML = '<h2 role="tab">Resources</h2>'],
            ['control-section-heading', group => group.previousElementSibling.innerHTML = '<h2>Settings</h2>'],
            ['closed-disclosure', group => group.parentElement.outerHTML = '<details><summary>Other</summary>' + group.parentElement.outerHTML + '</details>']
          ];
          return cases.map(([name, mutate]) => {
            container.innerHTML = original;
            container.removeAttribute('role');
            const group = container.querySelector('#cards');
            mutate(group);
            const current = document.querySelector('#cards');
            return [name, !!current && linkedImageCardTest.group(current)];
          });
        })()
      JAVASCRIPT
      expect(result.select { |_name, accepted| accepted }.map(&:first)).to eq(['complete'])
      expect(result.length).to eq(21)
    end
  end

  it 'preserves all repeated card occurrences without imposing a collection cap' do
    with_url_page('https://payments.example.test/products/payments', linked_image_card_document) do |page|
      page.add_script_tag(content: linked_image_card_source)
      result = page.evaluate(<<~JAVASCRIPT)
        (() => {
          const group = document.querySelector('#cards');
          group.innerHTML = Array.from({length: 125}, (_, index) =>
            `<a href="/same"><img src="/images/${index}.svg" alt="Card ${index}"><h5>Card ${index}</h5></a>`).join('');
          const accepted = linkedImageCardTest.group(group);
          linkedImageCardTest.cleanup(document.querySelector('#main'));
          return {accepted, names: Array.from(group.querySelectorAll('h5'), heading => heading.textContent)};
        })()
      JAVASCRIPT
      expect(result.fetch('accepted')).to be(true)
      expect(result.fetch('names')).to eq((0...125).map { |index| "Card #{index}" })
    end
  end
end
