# frozen_string_literal: true

require 'nokogiri'
require 'open3'

RSpec.describe FetchUtil::Extractor do
  include_context 'extractor integration helpers'

  it 'retains a report-owned code example without retaining adjacent controls' do
    html = <<~HTML
      <html><head><title>Research report</title></head><body>
        <main><article>
          <h1>Research report</h1>
          <p>This report describes the findings of a detailed study and explains how to reproduce its results.</p>
          <p>The published results include a carefully reviewed collection of data and methodological notes.</p>
          #{"<p>This detailed analysis provides reproducible evidence about the underlying data, its methodology, and the interpretation of findings across the published study.</p>" * 15}
          <div hidden><pre><code>HIDDEN_CODE_EXAMPLE</code></pre></div>
          <nav><div><pre><code>NAVIGATION_CODE_EXAMPLE</code></pre></div></nav>
          <form><div><pre><code>FORM_CODE_EXAMPLE</code></pre></div></form>
          <section><h2>Using the report</h2><section aria-label="Keep this research">
            <div class="mt-5 min-w-0 text-xs">
              <p>The closest API request for this report is shown below.</p>
              <div class="mt-2 overflow-hidden rounded-lg border border-white/[0.08] bg-white/[0.02]">
                <pre><code><span hidden>HIDDEN_CODE_FURNITURE</span><span>curl</span> "https://example.test/api/report?status=active&amp;sort=amount&amp;order=desc&amp;limit=100" -H "X-Key: YOUR_KEY"</code></pre>
                <p>https://example.test/api/report?status=active&amp;sort=amount&amp;order=desc&amp;limit=100</p>
                <div><button type="button">Copy curl</button><button type="button">Copy URL</button></div>
              </div>
              <p>The request returns current data rather than the historical snapshot described above.</p>
            </div>
          </section></section>
        </article></main>
        <aside><pre><code>unrelated sidebar command</code></pre></aside>
      </body></html>
    HTML

    with_url_page('https://example.test/reports/research', html) do |page|
      before = page.evaluate('document.body.outerHTML')
      inject_standalone_extractor(page)
      compiled = page.evaluate('window.FetchUtilExtract.extract({ reader_mode: true })')
      expect(compiled.fetch('markdown')).not_to include(
        'Copy curl', 'Copy URL', 'unrelated sidebar command',
        'HIDDEN_CODE_EXAMPLE', 'HIDDEN_CODE_FURNITURE', 'NAVIGATION_CODE_EXAMPLE', 'FORM_CODE_EXAMPLE'
      )
      expect(page.evaluate('document.body.outerHTML')).to eq(before)
      root = File.expand_path('../../..', __dir__)
      paths = File.readlines(File.join(root, 'websieve/manifest.txt'), chomp: true)
                  .reject { |line| line.empty? || line.start_with?('#') }
      source = paths.map { |path| File.read(File.join(root, 'websieve', path)) }.join("\n")
      source = source.sub('})(window);', 'window.__codeExampleReader = function() { return readabilityContent({}); }; })(window);')
      page.add_script_tag(content: source)
      payload = page.evaluate('window.__codeExampleReader()')

      expect(payload.fetch('html')).not_to include(
        'Copy curl', 'Copy URL', 'unrelated sidebar command',
        'HIDDEN_CODE_EXAMPLE', 'HIDDEN_CODE_FURNITURE', 'NAVIGATION_CODE_EXAMPLE', 'FORM_CODE_EXAMPLE'
      )
      result = page.evaluate('window.FetchUtilExtract.extract({ reader_mode: true })')
      expect(result.fetch('markdown')).not_to include(
        'Copy curl', 'Copy URL', 'unrelated sidebar command',
        'HIDDEN_CODE_EXAMPLE', 'HIDDEN_CODE_FURNITURE', 'NAVIGATION_CODE_EXAMPLE', 'FORM_CODE_EXAMPLE'
      )
      expect(page.evaluate('document.body.outerHTML')).to eq(before)

      url = 'https://example.test/api/report?status=active&sort=amount&order=desc&limit=100'
      command = %(curl "#{url}" -H "X-Key: YOUR_KEY")
      surfaces = {
        'initial compiled public Markdown' => [:markdown, compiled.fetch('markdown')],
        'direct raw readabilityContent HTML' => [:html, payload.fetch('html')],
        'later raw-source public Markdown' => [:markdown, result.fetch('markdown')]
      }
      surfaces.each do |label, (format, content)|
        original = content
        if format == :markdown
          content, stderr, status = Open3.capture3(
            'python3', '-c',
            "import sys; from markdown_it import MarkdownIt; print(MarkdownIt('commonmark').enable('table').render(sys.stdin.read()), end='')",
            stdin_data: content
          )
          expect(status.success?).to be(true), "#{label}: #{stderr}\n#{original}"
        end
        rendered = Nokogiri::HTML5.fragment(content)
        blocks = rendered.css('pre').select { |node| node.text.strip == command }
        paragraphs = rendered.css('p').select { |node| node.text.strip == url && node.ancestors('pre').empty? }
        failure = "#{label}:\n#{original}"
        expect(blocks.length).to eq(1), failure
        expect(paragraphs.length).to eq(1), failure
        ordered = rendered.css('pre, p')
        expect(ordered.index(blocks.first)).to be < ordered.index(paragraphs.first), failure
      end
    end
  end

  it 'does not protect a code wrapper when its mapped program has changed' do
    with_url_page('https://example.test/report', '<main><article><div><pre>original program</pre><p>original reference</p></div></article></main>') do |page|
      inject_standalone_extractor(page)
      root = File.expand_path('../../..', __dir__)
      paths = File.readlines(File.join(root, 'websieve/manifest.txt'), chomp: true)
                  .reject { |line| line.empty? || line.start_with?('#') }
      source = paths.map { |path| File.read(File.join(root, 'websieve', path)) }.join("\n")
      source = source.sub('})(window);', <<~JS)
        window.__codeOwnershipMutation = function() {
          var source = document.querySelector("main");
          var clone = source.cloneNode(true);
          var mapping = new Map();
          mapping.set(source, clone);
          var originals = source.querySelectorAll("*");
          var copies = clone.querySelectorAll("*");
          originals.forEach(function(node, index) { mapping.set(node, copies[index]); });
           var wrapper = clone.querySelector("div");
           normalizeCodeSurfaces(clone);
          var before = readabilityOwnedCodeExampleBlocks(clone, mapping).has(wrapper);
          clone.querySelector("pre").textContent = "altered program";
          var after = readabilityOwnedCodeExampleBlocks(clone, mapping).has(wrapper);
           clone.querySelector("pre").innerHTML = "<code>original program</code>";
          var controls = document.createElement("div");
           controls.innerHTML = "<button>Copy</button><span>Unrelated content</span>";
           wrapper.appendChild(controls);
           var withUnrelatedContent = readabilityOwnedCodeExampleBlocks(clone, mapping).has(wrapper);
           controls.remove();
            wrapper.appendChild(document.createTextNode("Unrelated direct text"));
             var withDirectText = readabilityOwnedCodeExampleBlocks(clone, mapping).has(wrapper);
             wrapper.lastChild.remove();
             controls.innerHTML = '<button>Copy</button><svg aria-label="Injected diagram"></svg>';
             wrapper.appendChild(controls);
             var withInjectedGraphic = readabilityOwnedCodeExampleBlocks(clone, mapping).has(wrapper);
             controls.remove();
            var paragraph = document.createElement("p");
            paragraph.textContent = "Unrelated injected paragraph";
            wrapper.appendChild(paragraph);
            var withInjectedParagraph = readabilityOwnedCodeExampleBlocks(clone, mapping).has(wrapper);
            paragraph.remove();
              wrapper.querySelector("p").textContent = "altered reference";
              var withChangedParagraph = readabilityOwnedCodeExampleBlocks(clone, mapping).has(wrapper);
              wrapper.querySelector("p").textContent = "original reference";
              wrapper.querySelector("p").innerHTML = "<svg><text>original reference</text></svg>";
              var withInjectedParagraphMarkup = readabilityOwnedCodeExampleBlocks(clone, mapping).has(wrapper);
              wrapper.querySelector("p").textContent = "original reference";
              clone.querySelector("pre").innerHTML = '<a href="https://example.test/injected">original program</a>';
             var withInjectedLink = readabilityOwnedCodeExampleBlocks(clone, mapping).has(wrapper);
              clone.querySelector("pre").innerHTML = "<code>original program</code>";
             source.querySelector("pre").hidden = true;
             var withHiddenSource = readabilityOwnedCodeExampleBlocks(clone, mapping).has(wrapper);
              return [before, after, withUnrelatedContent, withDirectText, withInjectedGraphic, withInjectedParagraph, withChangedParagraph,
                withInjectedParagraphMarkup, withInjectedLink, withHiddenSource];
        };
        })(window);
      JS
      page.add_script_tag(content: source)
      expect(page.evaluate('window.__codeOwnershipMutation()')).to eq([true, false, false, false, false, false, false, false, false, false])
    end
  end

  it 'does not construct live custom elements while checking code ownership' do
    html = '<main><article><div><pre><code><x-code-part>visible program</x-code-part></code></pre>' \
           '<div><button><x-code-part>Copy</x-code-part></button></div></div></article></main>'
    with_url_page('https://example.test/report', html) do |page|
      root = File.expand_path('../../..', __dir__)
      paths = File.readlines(File.join(root, 'websieve/manifest.txt'), chomp: true)
                  .reject { |line| line.empty? || line.start_with?('#') }
      source = paths.map { |path| File.read(File.join(root, 'websieve', path)) }.join("\n")
      source = source.sub('})(window);', <<~JS)
        window.__codeOwnershipConstructors = function() {
          var source = document.querySelector("main"), clone = source.cloneNode(true), mapping = new Map([[source, clone]]);
          var originals = source.querySelectorAll("*"), copies = clone.querySelectorAll("*");
          originals.forEach(function(node, index) { mapping.set(node, copies[index]); });
          normalizeCodeSurfaces(clone);
          window.__codeConstructionCount = 0;
          var protectedBlock = readabilityOwnedCodeExampleBlocks(clone, mapping).has(clone.querySelector("div"));
          return [protectedBlock, window.__codeConstructionCount];
        };
        })(window);
      JS
      page.evaluate(<<~JS)
        (() => {
          window.__codeConstructionCount = 0;
          customElements.define("x-code-part", class extends HTMLElement {
            constructor() { super(); window.__codeConstructionCount++; }
          });
          return !!customElements.get("x-code-part");
        })()
      JS
      page.add_script_tag(content: source)
      expect(page.evaluate('window.__codeOwnershipConstructors()')).to eq([true, 0])
    end
  end
end
