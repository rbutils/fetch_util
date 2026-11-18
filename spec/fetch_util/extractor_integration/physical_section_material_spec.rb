# frozen_string_literal: true

require 'spec_helper'
require 'support/extractor_integration_helpers'

RSpec.describe 'Source-owned physical section list arbitration' do
  include_context 'extractor integration helpers'

  def physical_section_material_source
    root = File.expand_path('../../..', __dir__)
    source = File.readlines(File.join(root, 'websieve/manifest.txt'), chomp: true)
                 .reject { |path| path.empty? || path.start_with?('#') }
                 .map { |path| File.read(File.join(root, 'websieve', path)) }.join("\n")
    ending = '})(window);'
    raise 'unexpected bundle ending' unless source.scan(ending).length == 1

    source.sub(ending, <<~JAVASCRIPT)
      window.physicalSectionMaterialProbe = function(primary, candidate, physical, legacy) {
        return withInertDomWork(function() {
          return withComposedDomRead(function() {
            var before = document.body.outerHTML;
            var reader = {
              contentType: "article", html: primary,
              sourceOwnedPhysicalSections: physical, sourceOwnedSections: legacy
            };
            var parsed = document.createElement("div");
            parsed.innerHTML = candidate;
            var list = {contentType: "list", html: candidate, markdown: normalizeText(parsed.textContent)};
            return {
              physicalLoss: sourceOwnedPhysicalSectionsListLoss(reader, list),
              legacyLoss: sourceOwnedFallbackListLoss(reader, list),
              unchanged: before === document.body.outerHTML
            };
          })({});
        })({});
      };
      window.physicalSectionMaterialWorkProbe = function(size) {
        return withInertDomWork(function() {
          return withComposedDomRead(function() {
            var before = document.body.outerHTML;
            var text = "Dense content ";
            var article = '<section><a href="/same">' + text.repeat(size) + '</a></section>';
            var list = '<section>' + ('<a href="/same">' + text + '</a>').repeat(size) + '</section>';
            var original = sourceOwnedListMaterialTokens;
            var result = {tokenizations: 0, tokens: 0};
            sourceOwnedListMaterialTokens = function(node, cache) {
              var missed = !cache.has(node);
              var tokens = original(node, cache);
              if (missed) {
                result.tokenizations += 1;
                result.tokens += tokens.length;
              }
              return tokens;
            };
            try {
              result.loss = sourceOwnedPhysicalSectionsListLoss(
                {sourceOwnedPhysicalSections: true, html: article}, {contentType: "list", html: list}
              );
              result.unchanged = before === document.body.outerHTML;
            } finally {
              sourceOwnedListMaterialTokens = original;
            }
            return result;
          })({});
        })({});
      };
      })(window);
    JAVASCRIPT
  end

  def physical_material(page, primary, candidate, physical: true, legacy: false)
    page.evaluate(
      'physicalSectionMaterialProbe(arguments[0], arguments[1], arguments[2], arguments[3])',
      primary, candidate, physical, legacy
    )
  end

  it 'reuses comparison tokens within a call without truncating material' do
    with_url_page('https://portal.example.test/', '<html><body>Unchanged source</body></html>') do |page|
      page.add_script_tag(content: physical_section_material_source)
      [[20, 23, 160], [40, 43, 320], [20, 23, 160]].each do |size, tokenizations, tokens|
        result = page.evaluate('physicalSectionMaterialWorkProbe(arguments[0])', size)
        expect(result).to eq(
          'loss' => true, 'unchanged' => true, 'tokenizations' => tokenizations, 'tokens' => tokens
        )
      end
    end
  end

  it 'requires complete heading roles and occurrences without excluding enriched candidates' do
    primary = '<section><h2>Public resources</h2><p>Complete service information.</p>' \
              '<h3>Regional services</h3><p>Local context.</p>' \
              '<h2>Public resources</h2><a href="/records">Explore records</a></section>'
    enriched = '<section><h2>Extra introduction</h2><h2>Public resources</h2>' \
               '<p>Complete service information.</p><h3>Regional services and more</h3><p>Local context.</p>' \
               '<h2>Public resources</h2><a href="/records">Explore records</a></section>'
    demoted = primary.sub('<h2>Public resources</h2>', '<p>Public resources</p>')
    changed_rank = primary.sub('<h3>Regional services</h3>', '<h4>Regional services</h4>')
    lost_occurrence = primary.sub('<h2>Public resources</h2><a', '<p>Public resources</p><a')
    moved_text = primary.sub('<h3>Regional services</h3>', '<h3>Regional</h3><p>services</p>')
    reordered = primary.sub('<h2>Public resources</h2><p>Complete service information.</p>' \
                            '<h3>Regional services</h3>',
                            '<h3>Public resources</h3><p>Complete service information.</p>' \
                            '<h2>Regional services</h2>')

    with_url_page('https://portal.example.test/', '<html><body>Unchanged source</body></html>') do |page|
      page.add_script_tag(content: physical_section_material_source)
      expect(physical_material(page, primary, primary)).to include('physicalLoss' => false, 'unchanged' => true)
      expect(physical_material(page, primary, enriched)).to include('physicalLoss' => false, 'unchanged' => true)
      [demoted, changed_rank, lost_occurrence, moved_text, reordered].each do |candidate|
        expect(physical_material(page, primary, candidate)).to include('physicalLoss' => true, 'unchanged' => true)
      end
      expect(physical_material(page, primary, demoted, physical: false))
        .to include('physicalLoss' => false, 'legacyLoss' => false, 'unchanged' => true)
    end
  end

  it 'compares heading media and ignores headings inside hidden or closed bodies' do
    primary = '<section><h2>Public <img src="/icon.svg" alt="resources"> resources</h2>' \
              '<div hidden><h3>Hidden heading</h3></div><div inert><h3>Inert heading</h3></div>' \
              '<div class="slick-slide" aria-hidden="true"><h3>Inactive heading</h3></div>' \
              '<details><summary>More information</summary><h3>Closed heading</h3></details></section>'
    complete = '<section><h2>Public <img src="/icon.svg" alt="resources"> resources</h2>' \
               '<p>More information</p></section>'
    moved_media = '<section><h2>Public resources</h2><img src="/icon.svg" alt="resources">' \
                  '<p>More information</p></section>'

    with_url_page('https://portal.example.test/', '<html><body>Unchanged source</body></html>') do |page|
      page.add_script_tag(content: physical_section_material_source)
      expect(physical_material(page, primary, complete)).to include('physicalLoss' => false, 'unchanged' => true)
      expect(physical_material(page, primary, moved_media)).to include('physicalLoss' => true, 'unchanged' => true)
    end
  end

  it 'keeps links attached to their own heading regardless of wrapper placement' do
    descendant = '<section><h2><a href="/resources">Public resources</a></h2>' \
                 '<p>Public resources</p></section>'
    ancestor = '<section><a href="/resources"><h2>Public resources</h2></a>' \
               '<p>Public resources</p></section>'
    enriched = '<section><h2><a href="/resources">Public resources and services</a></h2>' \
               '<p>Public resources</p></section>'
    moved = '<section><h2>Public resources</h2>' \
            '<p><a href="/resources">Public resources</a></p></section>'
    wrong_heading_url = '<section><h2><a href="/other">Public resources</a></h2>' \
                        '<p><a href="/resources">Public resources</a></p></section>'

    with_url_page('https://portal.example.test/', '<html><body>Unchanged source</body></html>') do |page|
      page.add_script_tag(content: physical_section_material_source)
      [descendant, ancestor].each do |primary|
        [descendant, ancestor, enriched].each do |candidate|
          expect(physical_material(page, primary, candidate)).to include('physicalLoss' => false, 'unchanged' => true)
        end
        [moved, wrong_heading_url].each do |candidate|
          expect(physical_material(page, primary, candidate)).to include('physicalLoss' => true, 'unchanged' => true)
        end
        expect(physical_material(page, primary, moved, physical: false))
          .to include('physicalLoss' => false, 'legacyLoss' => false, 'unchanged' => true)
      end
    end
  end

  it 'preserves linked heading text and repeated heading-link occurrences' do
    partial = '<section><h2>Public <a href="/resources">resources</a> guide</h2>' \
              '<p>Public resources guide</p></section>'
    moved_text = '<section><h2><a href="/resources">Public</a> resources guide</h2>' \
                 '<p>Public <a href="/resources">resources</a> guide</p></section>'
    repeated = '<section><h2><a href="/resources">Resources</a></h2>' \
               '<h2><a href="/resources">Resources</a></h2><p>Resources</p></section>'
    missing_occurrence = '<section><h2><a href="/resources">Resources</a></h2>' \
                         '<h2>Resources</h2><p><a href="/resources">Resources</a></p></section>'

    with_url_page('https://portal.example.test/', '<html><body>Unchanged source</body></html>') do |page|
      page.add_script_tag(content: physical_section_material_source)
      [partial, repeated].each do |primary|
        expect(physical_material(page, primary, primary)).to include('physicalLoss' => false, 'unchanged' => true)
      end
      expect(physical_material(page, partial, moved_text)).to include('physicalLoss' => true, 'unchanged' => true)
      expect(physical_material(page, repeated, missing_occurrence)).to include('physicalLoss' => true, 'unchanged' => true)
    end
  end

  it 'preserves repeated values and distinct links to the same destination' do
    primary = '<section><h2>Resources</h2><p>Dataset 7</p><p>Dataset 7</p>' \
              '<a href="/shared">All resources</a><a href="/shared">7 resources</a></section>'
    enriched = '<section><h2>Resources</h2><p>Dataset 7</p><p>Dataset 7</p>' \
               '<p>New information</p><a href="/shared">All resources</a><a href="/shared">7 resources</a></section>'
    missing = '<section><h2>Resources</h2><p>Dataset 7</p><p>Dataset 70</p>' \
              '<a href="/shared">All resources</a><a href="/shared">7 resources</a></section>'
    swapped = '<section><h2>Resources</h2><p>Dataset 7</p><p>Dataset 7</p>' \
              '<a href="/shared">7 resources</a><a href="/shared">All resources</a></section>'

    with_url_page('https://portal.example.test/', '<html><body>Unchanged source</body></html>') do |page|
      page.add_script_tag(content: physical_section_material_source)
      expect(physical_material(page, primary, primary)).to include('physicalLoss' => false, 'unchanged' => true)
      expect(physical_material(page, primary, enriched)).to include('physicalLoss' => false, 'unchanged' => true)
      expect(physical_material(page, primary, missing)).to include('physicalLoss' => true, 'unchanged' => true)
      expect(physical_material(page, primary, swapped)).to include('physicalLoss' => true, 'unchanged' => true)
    end
  end

  it 'requires repeated media without substituting a different image' do
    primary = '<section><h2>Resources</h2><img src="/map.png" alt="Community map">' \
              '<img src="/map.png" alt="Community map"></section>'
    missing = '<section><h2>Resources</h2><img src="/map.png" alt="Community map"></section>'
    replaced = '<section><h2>Resources</h2><img src="/map.png" alt="Community map">' \
               '<img src="/other.png" alt="Community map"></section>'

    with_url_page('https://portal.example.test/', '<html><body>Unchanged source</body></html>') do |page|
      page.add_script_tag(content: physical_section_material_source)
      expect(physical_material(page, primary, primary)).to include('physicalLoss' => false, 'unchanged' => true)
      expect(physical_material(page, primary, missing)).to include('physicalLoss' => true, 'unchanged' => true)
      expect(physical_material(page, primary, replaced)).to include('physicalLoss' => true, 'unchanged' => true)
    end
  end

  it 'ignores hidden and inactive bodies but requires visible disclosure summaries' do
    primary = '<section><h2>Resources</h2><p>Visible records</p>' \
              '<span aria-hidden="true">Ordinary ARIA content</span><div hidden>Hidden content</div>' \
              '<div inert>Inert content</div><div class="slick-slide" aria-hidden="true">Inactive slide</div>' \
              '<details><summary>More information</summary><p>Closed body</p></details></section>'
    complete = '<section><h2>Resources</h2><p>Visible records</p>' \
               '<span>Ordinary ARIA content</span><p>More information</p></section>'
    missing_summary = '<section><h2>Resources</h2><p>Visible records</p><span>Ordinary ARIA content</span></section>'

    with_url_page('https://portal.example.test/', '<html><body>Unchanged source</body></html>') do |page|
      page.add_script_tag(content: physical_section_material_source)
      expect(physical_material(page, primary, complete)).to include('physicalLoss' => false, 'unchanged' => true)
      expect(physical_material(page, primary, missing_summary)).to include('physicalLoss' => true, 'unchanged' => true)
    end
  end

  it 'leaves pre-existing fallback heading arbitration independent of the new physical flag' do
    primary = '<section><h2>Resources</h2><p>Dataset 7</p><a href="/all">All resources</a></section>'
    heading_only = '<section><h2>Resources</h2></section>'
    no_heading = '<section><h2>Different heading</h2></section>'

    with_url_page('https://portal.example.test/', '<html><body>Unchanged source</body></html>') do |page|
      page.add_script_tag(content: physical_section_material_source)
      expect(physical_material(page, primary, heading_only, physical: false, legacy: true))
        .to include('physicalLoss' => false, 'legacyLoss' => false, 'unchanged' => true)
      expect(physical_material(page, primary, no_heading, physical: false, legacy: true))
        .to include('physicalLoss' => false, 'legacyLoss' => true, 'unchanged' => true)
      expect(physical_material(page, primary, heading_only, physical: true, legacy: false))
        .to include('physicalLoss' => true, 'legacyLoss' => false, 'unchanged' => true)
      expect(physical_material(page, primary, no_heading, physical: false, legacy: false))
        .to include('physicalLoss' => false, 'legacyLoss' => false, 'unchanged' => true)
    end
  end
end
