# frozen_string_literal: true

require 'spec_helper'
require 'support/extractor_integration_helpers'
require 'nokogiri'
require 'open3'

RSpec.describe 'Populated inline fragment targets' do
  include_context 'extractor integration helpers'

  def populated_span_probe
    root = File.expand_path('../../../websieve', __dir__)
    paths = File.readlines(File.join(root, 'manifest.txt'), chomp: true)
                .reject { |line| line.empty? || line.start_with?('#') }
    source = paths.map { |path| File.read(File.join(root, path)) }.join("\n")
    raise 'private renderer boundary differs' unless source.scan('})(window);').length == 1

    source.sub('})(window);', <<~JS)
      window.populatedSpanMarkdown = withComposedDomRead(function(options) {
        var root = document.createElement('div');
        root.innerHTML = document.body.innerHTML;
        var targets = options.targets ? [] : null;
        var markdown = convertMarkdownRoot(root, false, true, !!options.preserve, options.units ? turndownBlockUnits : null, false, targets);
        return restoreSourceOwnedPopulatedTargets(targets && { markdown: markdown, targets: targets }, markdown);
      });
      window.populatedSpanCleanup = cleanupMarkdownNoise;
      window.populatedSpanExtract = fetchUtilExtractApi.extract;
      window.populatedSpanRestore = restoreSourceOwnedPopulatedTargets;
      window.populatedSpanMaterialize = materializedMarkdown;
      window.populatedSpanOutput = MarkdownMaterializationOutput;
      })(window);
    JS
  end

  def with_populated_span_markdown(html, url: 'https://publication.example.test/manual')
    with_url_page(url, html) do |page|
      before = page.evaluate('document.body.innerHTML')
      FetchUtil::Extractor.new.send(:inject_vendor_assets, page)
      page.add_script_tag(content: populated_span_probe)
      yield page
      expect(page.evaluate('document.body.innerHTML')).to eq(before)
    end
  end

  def rendered_populated_markdown(markdown)
    output, error, status = Open3.capture3(
      'python3', '-c',
      "from markdown_it import MarkdownIt; import sys; print(MarkdownIt('commonmark').render(sys.stdin.read()), end='')",
      stdin_data: markdown
    )
    raise "independent Markdown parser failed: #{error}" unless status.success?

    Nokogiri::HTML5.fragment(output)
  end

  it 'keeps populated numeric identities at their inline positions without changing labels or order' do
    html = '<div>Before <span id="first">5</span> first.</div>' \
      '<div><span id="repeated">10</span> then <span id="repeated">15</span>.</div>' \
      '<div><span id="line-1.1.5">20</span> Spoken words.</div>'
    with_populated_span_markdown(html) do |page|
      markdown = page.evaluate('populatedSpanMarkdown({preserve: true, targets: true})')
      expect(markdown).to include(
        'Before <a id="first"></a>5 first.',
        '<a id="repeated"></a>10 then <a id="repeated"></a>15.',
        '<a id="line-1&#46;1&#46;5"></a>20 Spoken words.'
      )
      ids = Nokogiri::HTML5.fragment(markdown).css('a[id]').map { |node| node['id'] }
      expect(ids).to eq(['first', 'repeated', 'repeated', 'line-1.1.5'])
    end
  end

  it 'keeps ordinary rendered output unchanged after declarations are removed' do
    html = '<h2>Complete <span id="heading-word">important</span> methods</h2>' \
      '<p>before<span id="between">middle</span>after, '\
      '<span id="space"> text </span>suffix and <span id="emphasis"><em>rich</em> label</span>.</p>' \
      '<p>Warning!<span id="linked"><a href="/guide">Manual</a></span> remains complete.</p>' \
      '<p>Before <a href="/guide"><span id="link-label">linked label</span></a> after.</p>' \
      '<p>Use <code>literal</code> and <span id="image"><img src="/image.png" alt="Diagram"></span>.</p>' \
      '<div>Number <span id="position">15</span> with its complete surrounding text.</div>'
    with_populated_span_markdown(html) do |page|
      marked = page.evaluate('populatedSpanMarkdown({preserve: true, targets: true})')
      plain = page.evaluate(<<~JS)
        (() => {
          const clone = document.body.cloneNode(true);
          clone.querySelectorAll('span[id]').forEach(span => span.removeAttribute('id'));
          const original = document.body.innerHTML;
          try {
            document.body.innerHTML = clone.innerHTML;
            return populatedSpanMarkdown({preserve: true});
          } finally { document.body.innerHTML = original; }
        })()
      JS
      expect(marked.gsub(%r{<a id="[^"]+"></a>}, '')).to eq(plain)
      expect(marked).to include('id="position"')
      expect(marked).not_to include('id="heading-word"', 'id="link-label"', 'id="image"', 'id="linked"')
    end
  end

  it 'excludes hidden, removed, interface and literal-program identities' do
    html = '<div>Visible <span id="visible">5</span> complete text.</div>' \
      '<div><span id="hidden" hidden>10</span> remains separate.</div>' \
      '<nav><span id="navigation">15</span></nav>' \
      '<div class="related-posts"><span id="related">20</span> Related promotion</div>' \
      '<pre><code>&lt;span id="literal"&gt;25&lt;/span&gt;</code></pre>'
    with_populated_span_markdown(html) do |page|
      markdown = page.evaluate('populatedSpanMarkdown({targets: true})')
      expect(markdown).to include('id="visible"', '```')
      expect(markdown).not_to include('<a id="hidden"></a>', '<a id="navigation"></a>',
                                      '<a id="related"></a>', '<a id="literal"></a>')
    end
  end

  it 'preserves a populated identity once in complete raw-block material' do
    html = '<a href="/resource"><div><div><span id="raw-target">5</span> Complete linked record.</div>' \
      '<p>Independent paragraph.</p></div></a>'
    with_populated_span_markdown(html) do |page|
      markdown = page.evaluate('populatedSpanMarkdown({preserve: true, targets: true})')
      expect(Nokogiri::HTML5.fragment(markdown).css('[id="raw-target"]').length).to eq(1)
      expect(markdown).to include('Complete', 'Independent paragraph.')
    end
  end

  it 'does not change CommonMark delimiter ownership around numeric spans' do
    html = '<div><em><span><span id="emphasis-number">5</span></span> italic words</em>.' \
      ' A [label](<span id="destination-number">6</span>) appears as text.</div>' \
      '<div>A [label]( <span id="spaced-destination">7</span> ) appears as text.</div>'
    with_populated_span_markdown(html) do |page|
      marked = page.evaluate('populatedSpanMarkdown({preserve: true, targets: true})')
      plain = page.evaluate(<<~JS)
        (() => {
          const clone = document.body.cloneNode(true);
          clone.querySelectorAll('span[id]').forEach(span => span.removeAttribute('id'));
          const original = document.body.innerHTML;
          try {
            document.body.innerHTML = clone.innerHTML;
            return populatedSpanMarkdown({preserve: true});
          } finally { document.body.innerHTML = original; }
        })()
      JS
      expect(marked).to eq(plain)
    end
  end

  it 'reinstates only collected declarations at their exact Unicode-aware positions' do
    html = '<div>🙂 Begin <a id="existing"></a> retained.<br>' \
      '<span id="first">5</span> plus <span id="second">10</span>.</div>'
    with_populated_span_markdown(html) do |page|
      markdown = page.evaluate('populatedSpanMarkdown({preserve: true, targets: true})')
      expect(markdown).to include('🙂 Begin <a id="existing"></a> retained.')
      expect(markdown).to include('<a id="first"></a>5 plus <a id="second"></a>10.')
    end
  end

  it 'leaves changed downstream Markdown untouched rather than guessing target positions' do
    with_populated_span_markdown('<div>Complete text.</div>') do |page|
      result = page.evaluate(<<~JS)
        (() => {
          const original = '🙂 published text';
          const targets = [{ offset: 3, declaration: '<a id="position"></a>' }];
          return populatedSpanRestore({ markdown: original, targets: targets }, original + ' changed');
        })()
      JS
      expect(result).to eq('🙂 published text changed')
    end
  end

  it 'maps targets only through unchanged materialized source spans' do
    with_populated_span_markdown('<div>Complete text.</div>') do |page|
      result = page.evaluate(<<~JS)
        (() => {
          const original = '🙂 <span id="a&#46;b"></span> repeat 5 repeat 10';
          const positions = [original.indexOf('id='), original.indexOf('repeat'), original.indexOf('10'), original.length];
          const targets = positions.map((offset, index) => ({ offset, declaration: `<a id="t${index}"></a>` }));
          const record = { markdown: original, targets };
          const markdown = populatedSpanMaterialize(original, false, record);
          return { markdown, restored: populatedSpanRestore(record, markdown), offsets: record.targets.map(target => target.offset) };
        })()
      JS
      expect(result.fetch('markdown')).to eq('🙂 <span id="a.b"></span> repeat 5 repeat 10')
      expect(result.fetch('restored')).to eq(
        '🙂 <span id="a.b"></span> <a id="t1"></a>repeat 5 repeat <a id="t2"></a>10<a id="t3"></a>'
      )
      expect(result.fetch('offsets').length).to eq(3)
    end
  end

  it 'drops rewritten boundaries and preserves repeated, unchanged and terminal positions' do
    with_populated_span_markdown('<div>Complete text.</div>') do |page|
      result = page.evaluate(<<~JS)
        (() => {
          const original = '🙂abcdef';
          const offsets = [0, 3, 3, 4, 5, 6, 7, 8];
          const targets = offsets.map((offset, index) => ({ offset, declaration: `<a id="t${index}"></a>` }));
          const record = { markdown: original, targets };
          const output = new populatedSpanOutput(original, record);
          output.replace(2, 3, 'a');
          output.replace(4, 6, 'X');
          const markdown = output.finish();
          const mismatched = { markdown: original + '!', targets: targets.slice() };
          const fallback = new populatedSpanOutput(original, mismatched);
          fallback.replace(4, 6, 'X');
          return {
            markdown,
            restored: populatedSpanRestore(record, markdown),
            offsets: record.targets.map(target => target.offset),
            fallback: fallback.finish(),
            mismatchMarkdown: mismatched.markdown,
            mismatchOffsets: mismatched.targets.map(target => target.offset)
          };
        })()
      JS
      expect(result.fetch('markdown')).to eq('🙂abXef')
      expect(result.fetch('restored')).to eq(
        '<a id="t0"></a>🙂a<a id="t1"></a><a id="t2"></a>bXe<a id="t6"></a>f<a id="t7"></a>'
      )
      expect(result.fetch('offsets')).to eq([0, 3, 3, 6, 7])
      expect(result.fetch('fallback')).to eq('🙂abXef')
      expect(result.fetch('mismatchMarkdown')).to eq('🙂abcdef!')
      expect(result.fetch('mismatchOffsets')).to eq([0, 3, 3, 4, 5, 6, 7, 8])
    end
  end

  it 'preserves locally safe dialogue targets without changing independently rendered material' do
    html = '<div>Actor&nbsp;<span> </span><br>' \
      "\n<span id='line-1.1.5'>5</span>He speaks.<br>" \
      "\n<span id='line-1.1.10'>10</span><span>&nbsp;</span>Another line.<br>" \
      "\n<span id='list-marker'>15</span>. A textual number, not a list.<br>" \
      "\n<span id='split-marker'>30</span><span>.</span><span> </span>Another textual number.<br>" \
      "\n<span id='newline-marker'>40</span>.\nAnother textual number.<br>" \
      "\nA [label](<span id='destination'>20</span>) stays text.<br>" \
      "\nLiteral &amp;#<span id='entity'>35</span>; remains text.<br>" \
      "\n<span id='later'>25</span>Later dialogue follows.</div>"
    with_populated_span_markdown(html) do |page|
      marked = page.evaluate('populatedSpanMarkdown({preserve: true, targets: true})')
      plain = page.evaluate(<<~JS)
        (() => {
          const clone = document.body.cloneNode(true);
          clone.querySelectorAll('span[id]').forEach(span => span.removeAttribute('id'));
          const original = document.body.innerHTML;
          try {
            document.body.innerHTML = clone.innerHTML;
            return populatedSpanMarkdown({preserve: true});
          } finally { document.body.innerHTML = original; }
        })()
      JS
      expect(marked.gsub(%r{<a id="[^"]+"></a>}, '')).to eq(plain)
      rendered = rendered_populated_markdown(marked)
      expect(rendered.css('a[id]').map { |node| node['id'] }).to eq(%w[line-1.1.5 line-1.1.10 later])
      rendered.css('a[id]').each(&:remove)
      expect(rendered.to_html).to eq(rendered_populated_markdown(plain).to_html)
      expect(rendered.text).to include('5He speaks.', '10 Another line.', '15. A textual number', '25Later dialogue')
      expect(marked).not_to include('id="list-marker"', 'id="split-marker"', 'id="newline-marker"',
                                    'id="destination"', 'id="entity"')
    end
  end

  it 'does not let numeric target markup change whether following prose survives cleanup' do
    numbers = (1..50).map { |number| "<span id='number-#{number}'>#{number}</span> " }.join
    continuation = 'The full authored continuation remains available to every reader. ' * 24
    html = "<div>#{"The material " * 5}#{numbers}<br>Related content<br>#{continuation}</div>"
    with_populated_span_markdown(html) do |page|
      marked, plain = page.evaluate(<<~JS)
        (() => {
          const marked = populatedSpanCleanup(populatedSpanMarkdown({preserve: true}));
          const clone = document.body.cloneNode(true);
          clone.querySelectorAll('span[id]').forEach(span => span.removeAttribute('id'));
          const original = document.body.innerHTML;
          try {
            document.body.innerHTML = clone.innerHTML;
            return [marked, populatedSpanCleanup(populatedSpanMarkdown({preserve: true}))];
          } finally { document.body.innerHTML = original; }
        })()
      JS
      expect(plain).to include(continuation.strip)
      expect(marked).to include(continuation.strip)
      expect(marked).to eq(plain)
      expect(marked).not_to include('<a id="number-')
    end
  end

  it 'retains ordinary trailing-promo cleanup when numeric targets precede the control' do
    numbers = (1..50).map { |number| "<span id='number-#{number}'>#{number}</span> " }.join
    prose = 'The complete published account contains independent substantive material. ' * 24
    html = "<div>#{prose}#{numbers}<br>Related content<br>Unrelated promoted material follows.</div>"
    with_populated_span_markdown(html) do |page|
      marked, plain = page.evaluate(<<~JS)
        (() => {
          const marked = populatedSpanCleanup(populatedSpanMarkdown({preserve: true}));
          const clone = document.body.cloneNode(true);
          clone.querySelectorAll('span[id]').forEach(span => span.removeAttribute('id'));
          const original = document.body.innerHTML;
          try {
            document.body.innerHTML = clone.innerHTML;
            return [marked, populatedSpanCleanup(populatedSpanMarkdown({preserve: true}))];
          } finally { document.body.innerHTML = original; }
        })()
      JS
      expect(plain).to include(prose.strip)
      expect(plain).not_to include('Unrelated promoted material follows.')
      expect(marked).to eq(plain)
    end
  end

  it 'retains eligible numeric targets through a physically proven indexed-play extraction' do
    scenes = (1..2).map do |act|
      (1..2).map do |scene|
        speech = (1..3).map do |line|
          "<span id='line-#{act}.#{scene}.#{line}'>#{line * 5}</span>" \
            "The complete published dialogue of act #{act}, scene #{scene}, line #{line} remains.<br>"
        end.join
        "<div><div>ACT #{act}</div><div id='line-#{act}.#{scene}.0'>" \
          "<div>Scene #{scene}</div>Actor speaks.<br>#{speech}</div></div>"
      end.join
    end.join
    html = "<title>Example - Entire Play</title><main><h1>Example - Entire Play</h1>" \
      "<div xmlns:html='http://www.w3.org/1999/xhtml'>#{scenes}</div></main>"
    with_populated_span_markdown(html) do |page|
      marked, plain = page.evaluate(<<~JS)
        (() => {
          const marked = populatedSpanExtract({});
          const spans = Array.from(document.querySelectorAll('span[id]'));
          const identities = spans.map(span => span.getAttribute('id'));
          try {
            spans.forEach(span => span.removeAttribute('id'));
            return [marked, populatedSpanExtract({})];
          } finally {
            spans.forEach((span, index) => span.setAttribute('id', identities[index]));
          }
        })()
      JS
      expect(marked.fetch('contentType')).to eq('article')
      expect(marked.fetch('readerMode')).to be(false)
      expect(marked.values_at('contentType', 'warnings', 'suspect')).to eq(
        plain.values_at('contentType', 'warnings', 'suspect')
      )
      marked_html = rendered_populated_markdown(marked.fetch('markdown'))
      plain_html = rendered_populated_markdown(plain.fetch('markdown'))
      new_ids = (1..2).flat_map { |act| (1..2).flat_map { |scene| (1..3).map { |line| "line-#{act}.#{scene}.#{line}" } } }
      expect(marked_html.css('a[id]').map { |anchor| anchor['id'] }).to eq(new_ids)
      marked_html.css('a[id]').each do |anchor|
        expect(anchor.next_sibling.text).to match(/\A(?:5|10|15)The complete published dialogue/)
        anchor.remove
      end
      expect(marked_html.to_html).to eq(plain_html.to_html)
      expect(marked.fetch('html')).to include(*new_ids)
    end
  end

  it 'does not change language warnings when indexed-play targets add no visible words' do
    scenes = (1..2).map do |act|
      (1..2).map do |scene|
        dialogue = (1..20).map do |line|
          "<span id='position-#{act}-#{scene}-#{line}'>#{line * 5}</span>mot<br>"
        end.join
        "<div><div>ACT #{act}</div><div id='line-#{act}.#{scene}.0'>" \
          "<div>Scene #{scene}</div><div id='line-#{act}.#{scene}.1'>les</div>#{dialogue}</div></div>"
      end.join
    end.join
    html = "<title>Example - Entire Play</title><main><h1>Example - Entire Play</h1>" \
      "<div xmlns:html='http://www.w3.org/1999/xhtml'>#{scenes}</div></main>"
    with_populated_span_markdown(html, url: 'https://publication.example.test/fr/1234') do |page|
      marked, plain = page.evaluate(<<~JS)
        (() => {
          const marked = populatedSpanExtract({});
          const spans = Array.from(document.querySelectorAll('span[id]'));
          const identities = spans.map(span => span.getAttribute('id'));
          try {
            spans.forEach(span => span.removeAttribute('id'));
            return [marked, populatedSpanExtract({})];
          } finally {
            spans.forEach((span, index) => span.setAttribute('id', identities[index]));
          }
        })()
      JS
      expect(marked.fetch('contentType')).to eq('article')
      expect(marked.fetch('readerMode')).to be(false)
      expect(rendered_populated_markdown(marked.fetch('markdown')).css('a[id^="position-"]').length).to eq(80)
      expect(plain.fetch('warnings')).not_to include('url_content_mismatch')
      expect(marked.values_at('warnings', 'suspect')).to eq(plain.values_at('warnings', 'suspect'))
    end
  end

  it 'matches whole and block-unit conversion for populated targets' do
    html = '<section><h2>Published heading</h2><div>Complete <span id="position">5</span> text.</div></section>' \
      '<section><div>Another <span id="position-two">10</span> record.</div></section>'
    with_populated_span_markdown(html) do |page|
      whole = page.evaluate('populatedSpanMarkdown({preserve: true, targets: true})')
      units = page.evaluate('populatedSpanMarkdown({preserve: true, units: true, targets: true})')
      expect(units).to eq(whole)
      expect(units).to include('id="position"', 'id="position-two"')
    end
  end
end
