# frozen_string_literal: true

require 'spec_helper'
require 'support/extractor_integration_helpers'

RSpec.describe 'SVG accessible links' do
  include_context 'extractor integration helpers'

  it 'preserves visible chart link labels through SVG conversion and list metadata independently' do
    directory = File.expand_path('../../../websieve', __dir__)
    source = File.readlines(File.join(directory, 'manifest.txt'), chomp: true)
                 .reject { |line| line.empty? || line.start_with?('#') }
                 .map { |file| File.read(File.join(directory, file)) }.join("\n")
    probe = <<~JS
      window.svgLinksProbe = function() {
        var root = document.querySelector('main').cloneNode(true);
        var svg = root.querySelector('svg');
        pruneInlineSvgVisibility(svg);
        var figure = document.createElement('div');
        appendSvgMarkdownMaterial(svg, figure, new Set(svgMaterialTextNodes(svg)));
        preserveAccessibleLinkLabels(figure);
        var converted = Array.from(figure.querySelectorAll('a')).map(function(link) {
          return [link.getAttribute('href'), link.textContent];
        });
        var metadata = listUnrepresentedMetadataReferences({ root: root, items: [] }, []);
        return {converted: converted, metadata: metadata.map(function(part) { return part.markdown; })};
      };
    JS
    source = source.sub('})(window);', "#{probe}\n})(window);")
    html = <<~HTML
      <html><body><main><svg xmlns="http://www.w3.org/2000/svg"><text>Chart axis</text>
      <a href="/january" aria-label="January"><rect width="10" height="10"></rect></a>
      <a href="/february" aria-label="Ignored name"><text>Visible February</text></a>
      <a href="/private" aria-label="Private label" style="visibility:hidden"><rect width="10" height="10"></rect></a>
      <a href="/hidden" aria-label="Hidden label" style="display:none"><rect width="10" height="10"></rect></a>
      </svg></main></body></html>
    HTML
    with_url_page('https://example.test/chart', html) do |page|
      page.add_script_tag(content: source)
      result = page.evaluate('svgLinksProbe()')
      expect(result.fetch('converted')).to include(['https://example.test/january', 'January'],
                                                   ['https://example.test/february', 'Visible February'])
      expect(result.fetch('converted').flatten).not_to include('Private label', 'Hidden label')
      expect(result.fetch('metadata')).to include('[January](https://example.test/january)')
      expect(result.fetch('metadata').join).not_to include('Private label', 'Hidden label')
    end
  end
end
