# frozen_string_literal: true

require 'spec_helper'
require 'cgi'
require 'nokogiri'
require 'open3'

RSpec.describe 'Complete authored block program boundary lines' do
  include_context 'extractor integration helpers'

  def boundary_manual(content, profile: false)
    generator = profile ? '<meta name="generator" content="WordPress 6.8">' : ''
    content_class = profile ? ' class="entry-content"' : ''
    <<~HTML
      <html><head><title>Program Line Boundary Manual</title>#{generator}</head><body>
      <article role="main"#{content_class}><h1>Program Line Boundary Manual</h1>
      <p>This independent technical manual publishes complete instruction examples and explains their observable effects.
      Every materialized example belongs to its physical source position, including its initial and final blank lines.</p>
      <section><h2>Instruction examples</h2>
      <p>These complete programs show the exact authored instructions. The surrounding explanation supplies context
      without changing the literal bytes, adding lines, removing blank lines or combining independent examples.</p>
      #{content}</section>
      <section><h2>Reference context</h2>
      <p>The complete <a href="https://reference.example.test/manual?edition=full&amp;view=text#instructions">instruction reference</a>
      describes the same published examples and remains independent from their source line bindings.</p>
      </section></article></body></html>
    HTML
  end

  def observe_boundaries(content, profile: false)
    with_url_page('https://reference.example.test/manual/', boundary_manual(content, profile: profile)) do |page|
      before = page.evaluate('document.body.outerHTML')
      source_programs = page.evaluate('Array.from(document.querySelectorAll("pre"), node => node.textContent)')
      payload = extract(page)
      expect(page.evaluate('document.body.outerHTML')).to eq(before)
      expect(payload.fetch('hostAware')).to be(true) if profile
      native = Nokogiri::HTML5.fragment(payload.fetch('html'))
      expect(native.text).to include('This independent technical manual', 'Reference context')
      expect(payload.fetch('markdown')).to include(
        'Instruction examples',
        'https://reference.example.test/manual?edition=full&view=text#instructions'
      )
      yield native, payload, source_programs
    end
  end

  def boundary_markdown_document(markdown)
    script = 'import sys; from markdown_it import MarkdownIt; print(MarkdownIt("commonmark").render(sys.stdin.read()), end="")'
    html, error, status = Open3.capture3('python3', '-c', script, stdin_data: markdown)
    raise "Independent Markdown parser failed: #{error}" unless status.success?

    Nokogiri::HTML5.fragment(html)
  end

  def complete_fenced_programs(markdown)
    boundary_markdown_document(markdown).css('pre').map(&:text)
  end

  it 'preserves both trailing authored line feeds in a bare PRE' do
    program = "  execute('alpha')\n\n"
    observe_boundaries("<pre>#{CGI.escapeHTML(program)}</pre>") do |native, payload, source_programs|
      expect(source_programs).to eq([program])
      expect(native.css('pre').map(&:text)).to eq(source_programs)
      expect(complete_fenced_programs(payload.fetch('markdown'))).to eq(source_programs)
    end
  end

  it 'preserves complete leading and trailing lines in two independent equal PRE CODE programs' do
    program = "\n\n\tconst π = '😀';\n````\nfinish(π);\n\n"
    content = (1..2).map do |index|
      "<section><h3>Independent example #{index}</h3><pre><code>#{CGI.escapeHTML(program)}</code></pre></section>"
    end.join
    observe_boundaries(content) do |native, payload, source_programs|
      expect(source_programs).to eq([program, program])
      expect(native.css('pre').map(&:text)).to eq(source_programs)
      expect(complete_fenced_programs(payload.fetch('markdown'))).to eq(source_programs)
    end
  end

  it 'keeps named targets and the complete reference at their exact full-program offsets' do
    destination = 'https://reference.example.test/operation?edition=full&view=text#report'
    content = "<pre><code>\n<a id=\"program-start\" name=\"program-start\"></a>\n  begin(" \
      "<a href=\"#{CGI.escapeHTML(destination)}\">target()</a>);\n\n" \
      '<a id="program-end" name="program-end"></a></code></pre>'
    expected = "\n\n  begin(target());\n\n"
    observe_boundaries(content) do |native, payload, source_programs|
      expect(source_programs).to eq([expected])
      code = native.at_css('pre code')
      expect(code.text).to eq(expected)
      expect(code.at_css('#program-start').xpath('preceding-sibling::node()').map(&:text).join).to eq("\n")
      expect(code.at_css('#program-end').xpath('preceding-sibling::node()').map(&:text).join).to eq(expected)
      expect(code.at_css('a[href]')['href']).to eq(destination)
      expect(code.at_css('a[href]').text).to eq('target()')
      published = boundary_markdown_document(payload.fetch('markdown')).at_css('pre code')
      expect(published).not_to be_nil
      expect(published.text).to eq(expected)
      expect(published.at_css('#program-start').xpath('preceding-sibling::node()').map(&:text).join).to eq("\n")
      expect(published.at_css('#program-end').xpath('preceding-sibling::node()').map(&:text).join).to eq(expected)
      expect(published.at_css('a[href]')['href']).to eq(destination)
      expect(published.at_css('a[href]').text).to eq('target()')
    end
  end

  it 'preserves authored text boundary lines around structural code lines and their bindings' do
    destination = 'https://reference.example.test/operation?edition=full&view=text#report'
    prefix = "\n\n  "
    suffix = "  \n\n"
    controls = ['', '<button>UNPUBLISHED_BOUNDARY_CONTROL_304</button>']
    content = controls.each_with_index.map do |control, index|
      "<pre><code>#{prefix}<div>const π = '😀';</div>#{control}" \
        "<div><a id=\"structural-boundary-#{index}\" name=\"structural-boundary-#{index}\"></a>" \
        "<a href=\"#{CGI.escapeHTML(destination)}\">run()</a></div>#{suffix}</code></pre>"
    end.join
    expected_prefix = "#{prefix}const π = '😀';\n"
    expected = "#{expected_prefix}run()#{suffix}"
    observe_boundaries(content, profile: true) do |native, payload, source_programs|
      expect(source_programs).to eq(controls.map { |control|
        "#{prefix}const π = '😀';#{control.empty? ? "" : "UNPUBLISHED_BOUNDARY_CONTROL_304"}run()#{suffix}"
      })
      [native, boundary_markdown_document(payload.fetch('markdown'))].each do |document|
        expect(document.css('pre').map(&:text)).to eq([expected, expected])
        document.css('pre code').each_with_index do |code, index|
          target = code.at_css("#structural-boundary-#{index}")
          expect(target).not_to be_nil
          preceding = target.xpath('preceding-sibling::node()').map(&:text).join
          expect(preceding).to eq(expected_prefix)
          expect(preceding.encode(Encoding::UTF_16LE).bytesize / 2).to eq(20)
          expect(code.css('a[href]').map { |node| [node['href'], node.text] }).to eq([[destination, 'run()']])
        end
      end
      [payload.fetch('html'), payload.fetch('markdown')].each do |value|
        expect(value).not_to include('UNPUBLISHED_BOUNDARY_CONTROL_304')
      end
    end
  end

  it 'restores an empty line target without importing CSS-hidden boundary lines or targets' do
    content = "<pre><code><span style=\"display:none\">\n</span>" \
      '<a id="display-none-line" name="display-none-line" style="display:none"></a>' \
      '<a id="visible-line" href="#visible-line" style="visibility:hidden"></a>run()' \
      "<span style=\"display:none\">\n\n</span></code></pre>" \
      '<pre style="display:none"><code><a id="unpublished-line"></a>unpublished_program()</code></pre>'
    observe_boundaries(content, profile: true) do |native, payload, source_programs|
      expect(source_programs).to eq(["\nrun()\n\n", 'unpublished_program()'])
      expect(native.css('pre').map(&:text)).to eq(['run()'])
      code = native.at_css('pre code')
      expect(code.at_css('#display-none-line')['name']).to eq('display-none-line')
      expect(code.at_css('#display-none-line').xpath('preceding-sibling::node()').map(&:text).join).to eq('')
      expect(code.at_css('#visible-line')['href']).to eq('https://reference.example.test/manual/#visible-line')
      expect(code.at_css('#visible-line').xpath('preceding-sibling::node()').map(&:text).join).to eq('')
      expect(complete_fenced_programs(payload.fetch('markdown'))).to eq(["run()\n"])
      [payload.fetch('html'), payload.fetch('markdown')].each do |value|
        expect(value).not_to include('unpublished-line', 'unpublished_program()')
      end
    end
  end

  it 'filters hidden structural code lines before calculating restored target offsets' do
    content = '<pre><code><div style="display:none"><a id="unpublished-line"></a>HIDDEN_STRUCTURAL_304</div>' \
      '<div><a id="visible-line" href="#visible-line" style="visibility:hidden"></a>run()</div>' \
      '<div style="display:none">HIDDEN_TRAILING_304</div></code></pre>'
    observe_boundaries(content, profile: true) do |native, payload, _source_programs|
      code = native.at_css('pre code')
      expect(native.css('pre').map(&:text)).to eq(['run()'])
      expect(code.at_css('#visible-line')['href']).to eq('https://reference.example.test/manual/#visible-line')
      expect(code.at_css('#visible-line').xpath('preceding-sibling::node()').map(&:text).join).to eq('')
      expect(complete_fenced_programs(payload.fetch('markdown'))).to eq(["run()\n"])
      [payload.fetch('html'), payload.fetch('markdown')].each do |value|
        expect(value).not_to include('unpublished-line', 'HIDDEN_STRUCTURAL_304', 'HIDDEN_TRAILING_304')
      end
    end
  end

  it 'keeps visible boundary lines and linked bindings after source visibility projection' do
    prefix = "\nconst π = '😀';\n"
    destination = 'https://reference.example.test/operation?edition=full&view=text#report'
    content = "<pre><code><span style=\"display:none\">\n</span>#{prefix}" \
      '<a id="visible-line" href="#visible-line" style="visibility:hidden"></a>' \
      "<a href=\"#{CGI.escapeHTML(destination)}\">run()</a>\n\n" \
      '<span style="display:none"><a href="https://reference.example.test/unpublished">HIDDEN_REFERENCE_304</a></span>' \
      '</code></pre>'
    expected = "#{prefix}run()\n\n"
    observe_boundaries(content, profile: true) do |native, payload, _source_programs|
      published = boundary_markdown_document(payload.fetch('markdown'))
      [native, published].each do |document|
        code = document.at_css('pre code')
        expect(document.css('pre').map(&:text)).to eq([expected])
        expect(code.at_css('#visible-line').xpath('preceding-sibling::node()').map(&:text).join).to eq(prefix)
        expect(code.at_css("a[href='#{destination}']").text).to eq('run()')
      end
      [payload.fetch('html'), payload.fetch('markdown')].each do |value|
        expect(value).not_to include('HIDDEN_REFERENCE_304', '/unpublished')
      end
    end
  end

  it 'retains ordinary inline normalization and excludes positively hidden programs' do
    content = "<p>Legacy <tt>\nlegacy()\n</tt> remains ordinary inline code.</p>" \
      '<pre><code>exact_program()</code></pre>' \
      '<div hidden style="display:none"><pre><code>SOURCE_HIDDEN_PROGRAM_304</code></pre></div>'
    observe_boundaries(content) do |native, payload, _source_programs|
      expect(native.at_css('p code').text).to eq('legacy()')
      expect(payload.fetch('markdown')).to include('`legacy()`')
      expect(native.css('pre').map(&:text)).to eq(['exact_program()'])
      # CommonMark terminates a nonempty fenced program's final line with LF.
      expect(complete_fenced_programs(payload.fetch('markdown'))).to eq(["exact_program()\n"])
      expect(payload.fetch('markdown')).not_to include('SOURCE_HIDDEN_PROGRAM_304')
    end
  end

  it 'retains nested empty bindings without restoring removed wrappers or their hidden text' do
    prefix = "\nconst π = '😀';\n"
    destination = 'https://reference.example.test/operation?edition=full&view=text#report'
    content = "<pre><code>#{prefix}<span style=\"visibility:hidden\">HIDDEN_NESTED_TEXT_304" \
      '<span><a id="nested-line" name="nested-line" href="#nested-line"></a></span></span>' \
      '<span style="display:none"><span><a id="unpublished-ancestor-line"></a>HIDDEN_ANCESTOR_304</span></span>' \
      "<a href=\"#{CGI.escapeHTML(destination)}\">run()</a>\n\n</code></pre>" \
      '<pre style="display:none"><code><a id="unpublished-program-line"></a>HIDDEN_PROGRAM_304</code></pre>'
    expected = "#{prefix}run()\n\n"
    observe_boundaries(content, profile: true) do |native, payload, _source_programs|
      published = boundary_markdown_document(payload.fetch('markdown'))
      [native, published].each do |document|
        expect(document.css('pre').map(&:text)).to eq([expected])
        code = document.at_css('pre code')
        target = code.at_css('#nested-line')
        expect(target).not_to be_nil
        expect(target['name']).to eq('nested-line')
        expect(target['href']).to eq('https://reference.example.test/manual/#nested-line')
        expect(target.xpath('preceding-sibling::node()').map(&:text).join).to eq(prefix)
        expect(code.at_css("a[href='#{destination}']").text).to eq('run()')
      end
      [payload.fetch('html'), payload.fetch('markdown')].each do |value|
        expect(value).not_to include(
          'HIDDEN_NESTED_TEXT_304', 'unpublished-ancestor-line', 'HIDDEN_ANCESTOR_304',
          'unpublished-program-line', 'HIDDEN_PROGRAM_304'
        )
      end
    end
  end

  it 'keeps excluded target ancestry when a CSS-hidden wrapper is removed' do
    prefix = "\nconst π = '😀';\n"
    destination = 'https://reference.example.test/operation?edition=full&view=text#report'
    content = "<pre><code>#{prefix}" \
      '<span aria-hidden="true" style="visibility:hidden"><a id="unpublished-aria-line" name="unpublished-aria-line"></a></span>' \
      '<span hidden style="visibility:hidden"><a id="unpublished-hidden-line"></a></span>' \
      '<span role="button" style="visibility:hidden"><a id="unpublished-control-line"></a></span>' \
      '<span style="visibility:hidden"><a id="published-nested-line" name="published-nested-line"></a></span>' \
      "<a href=\"#{CGI.escapeHTML(destination)}\">run()</a>\n\n</code></pre>"
    expected = "#{prefix}run()\n\n"
    observe_boundaries(content, profile: true) do |native, payload, _source_programs|
      published = boundary_markdown_document(payload.fetch('markdown'))
      [native, published].each do |document|
        expect(document.css('pre').map(&:text)).to eq([expected])
        code = document.at_css('pre code')
        target = code.at_css('#published-nested-line')
        expect(target).not_to be_nil
        expect(target['name']).to eq('published-nested-line')
        expect(target.xpath('preceding-sibling::node()').map(&:text).join).to eq(prefix)
        expect(code.at_css("a[href='#{destination}']").text).to eq('run()')
        expect(code.css('a[id]').map { |node| node['id'] }).to eq(['published-nested-line'])
      end
      [payload.fetch('html'), payload.fetch('markdown')].each do |value|
        expect(value).not_to include('unpublished-aria-line', 'unpublished-hidden-line', 'unpublished-control-line')
      end
    end
  end

  it 'keeps surviving block lines and edge targets when empty structural carriers are removed' do
    destination = 'https://reference.example.test/operation?edition=full&view=text#report'
    linked_line = "<div><a href=\"#{CGI.escapeHTML(destination)}\">run()</a></div>"
    leading = '<div style="visibility:hidden"><a id="leading-block-line" name="leading-block-line"></a></div>'
    interior = '<div style="visibility:hidden"><a id="interior-block-line" name="interior-block-line"></a></div>'
    trailing = '<div style="visibility:hidden"><a id="trailing-block-line" name="trailing-block-line"></a></div>'
    content = "<pre><code>#{leading}#{linked_line}<div>end()</div></code></pre>" \
      "<pre><code>#{linked_line}#{interior}<div>end()</div></code></pre>" \
      "<pre><code>#{linked_line}<div>end()</div>#{trailing}</code></pre>"
    expected = "run()\nend()"
    observe_boundaries(content, profile: true) do |native, payload, _source_programs|
      published = boundary_markdown_document(payload.fetch('markdown'))
      [native, published].each do |document|
        expect(document.css('pre').map(&:text)).to eq([expected, expected, expected])
        programs = document.css('pre code')
        leading_target = programs[0].at_css('#leading-block-line')
        trailing_target = programs[2].at_css('#trailing-block-line')
        expect(leading_target).not_to be_nil
        expect(trailing_target).not_to be_nil
        expect(leading_target['name']).to eq('leading-block-line')
        expect(trailing_target['name']).to eq('trailing-block-line')
        expect(leading_target.xpath('preceding-sibling::node()').map(&:text).join).to eq('')
        expect(trailing_target.xpath('preceding-sibling::node()').map(&:text).join).to eq(expected)
        programs.each do |code|
          expect(code.css('a[href]').map { |node| [node['href'], node.text] }).to eq([[destination, 'run()']])
          expect(code.at_css('a[href]').xpath('preceding-sibling::node()').map(&:text).join).to eq('')
        end
      end
    end
  end

  it 'excludes control breaks without removing visible BR or authored text boundary lines' do
    destination = 'https://reference.example.test/operation?edition=full&view=text#report'
    cases = [
      ['<br aria-hidden="true">', '', 'run()', 0],
      ['', '<br aria-hidden="true">', 'run()', 0],
      ['<br role="button">', '', 'run()', 0],
      ['', '<br role="button">', 'run()', 0],
      ['<br hidden>', '', 'run()', 0],
      ['<br>', '', "\nrun()", 1],
      ['', '<br>', "run()\n", 0],
      ["\n", "\n\n", "\nrun()\n\n", 1]
    ]
    content = cases.each_with_index.map do |(leading, trailing, _text, _offset), index|
      "<pre><code>#{leading}<a id=\"boundary-line-#{index}\"></a>" \
        "<a href=\"#{CGI.escapeHTML(destination)}\">run()</a>#{trailing}</code></pre>"
    end.join
    observe_boundaries(content, profile: true) do |native, payload, _source_programs|
      [native, boundary_markdown_document(payload.fetch('markdown'))].each do |document|
        expect(document.css('pre').map(&:text)).to eq(cases.map { |item| item[2] })
        document.css('pre code').each_with_index do |code, index|
          target = code.at_css("#boundary-line-#{index}")
          expect(target).not_to be_nil
          preceding = target.xpath('preceding-sibling::node()').map(&:text).join
          expect(preceding.encode(Encoding::UTF_16LE).bytesize / 2).to eq(cases[index][3])
          expect(code.css('a[href]').map { |node| [node['href'], node.text] }).to eq([[destination, 'run()']])
        end
      end
    end
  end

  it 'excludes structural control lines without removing visible empty line boundaries' do
    destination = 'https://reference.example.test/operation?edition=full&view=text#report'
    hidden_line = '<div aria-hidden="true">UNPUBLISHED_STRUCTURAL_304</div>'
    control_line = '<div role="button">UNPUBLISHED_CONTROL_304</div>'
    cases = [
      [hidden_line, '', '', "run()\nend()", 0],
      ['', '', hidden_line, "run()\nend()", 0],
      ['', hidden_line, '', "run()\nend()", 0],
      [control_line, '', '', "run()\nend()", 0],
      ['', control_line, '', "run()\nend()", 0],
      ['<div></div>', '', '', "\nrun()\nend()", 1],
      ['', '', '<div></div>', "run()\nend()\n", 0]
    ]
    content = cases.each_with_index.map do |(leading, middle, trailing, _text, _offset), index|
      "<pre><code>#{leading}<div><a id=\"structural-line-#{index}\"></a>" \
        "<a href=\"#{CGI.escapeHTML(destination)}\">run()</a></div>#{middle}<div>end()</div>#{trailing}</code></pre>"
    end.join
    observe_boundaries(content, profile: true) do |native, payload, _source_programs|
      [native, boundary_markdown_document(payload.fetch('markdown'))].each do |document|
        expect(document.css('pre').map(&:text)).to eq(cases.map { |item| item[3] })
        document.css('pre code').each_with_index do |code, index|
          target = code.at_css("#structural-line-#{index}")
          expect(target).not_to be_nil
          preceding = target.xpath('preceding-sibling::node()').map(&:text).join
          expect(preceding.encode(Encoding::UTF_16LE).bytesize / 2).to eq(cases[index][4])
          expect(code.css('a[href]').map { |node| [node['href'], node.text] }).to eq([[destination, 'run()']])
        end
      end
      [payload.fetch('html'), payload.fetch('markdown')].each do |value|
        expect(value).not_to include('UNPUBLISHED_STRUCTURAL_304', 'UNPUBLISHED_CONTROL_304')
      end
    end
  end

  it 'excludes every unpublished editor line without deleting editors that have no authored line nodes' do
    content = [false, true].map do |legacy|
      editor_class = legacy ? 'CodeMirror' : 'cm-editor'
      content_class = legacy ? 'CodeMirror-code' : 'cm-content'
      line_tag = legacy ? 'pre' : 'div'
      line_class = legacy ? 'CodeMirror-line' : 'cm-line'
      excluded = ['role="button"', 'hidden', 'aria-hidden="true"'].each_with_index.map do |attribute, index|
        marker = "UNPUBLISHED_EDITOR_ONLY_304_#{legacy}_#{index}"
        "<div class=\"#{editor_class}\"><div class=\"#{content_class}\">" \
          "<#{line_tag} class=\"#{line_class}\" #{attribute}>" \
          "<a id=\"#{marker}_TARGET\"></a>#{marker}</#{line_tag}></div></div>"
      end.join
      excluded + "<div class=\"#{editor_class}\"><div class=\"#{content_class}\">" \
        "<p>Editor documentation without authored lines #{legacy} remains published.</p></div></div>"
    end.join
    observe_boundaries(content, profile: true) do |native, payload, _source_programs|
      [native.text, payload.fetch('markdown')].each do |text|
        expect(text).to include(
          'Editor documentation without authored lines false remains published.',
          'Editor documentation without authored lines true remains published.'
        )
      end
      [payload.fetch('html'), payload.fetch('markdown')].each do |value|
        expect(value).not_to include('UNPUBLISHED_EDITOR_ONLY_304')
      end
    end
  end

  it 'excludes editor control lines and their ancestry without discarding visible empty editor lines' do
    destination = 'https://reference.example.test/operation?edition=full&view=text#report'
    cases = [
      ['control', 'program', 'run()', 0],
      ['program', 'control', 'run()', 0],
      ['program', 'control', 'end', "run()\nend()", 0],
      ['control-wrapper', 'program', 'run()', 0],
      ['program', 'control-wrapper', 'run()', 0],
      ['hidden', 'program', 'run()', 0],
      ['aria-hidden', 'program', 'run()', 0],
      ['empty', 'program', "\nrun()", 1],
      ['program', 'empty', "run()\n", 0],
      ['program', 'empty', 'end', "run()\n\nend()", 0]
    ]
    expected_programs = []
    expected_offsets = []
    content = [false, true].flat_map do |legacy|
      cases.map do |parts|
        expected_offsets << parts[-1]
        expected_programs << parts[-2]
        index = expected_programs.length - 1
        line_tag = legacy ? 'pre' : 'div'
        line_class = legacy ? 'CodeMirror-line' : 'cm-line'
        lines = parts[0...-2].map do |kind|
          attributes = { 'control' => ' role="button"', 'hidden' => ' hidden', 'aria-hidden' => ' aria-hidden="true"' }
          text = case kind
                 when 'program'
                   "<a id=\"editor-line-#{index}\"></a><a href=\"#{CGI.escapeHTML(destination)}\">run()</a>"
                 when 'end' then 'end()'
                 when 'empty' then ''
                 else 'UNPUBLISHED_EDITOR_LINE_304'
                 end
          line = "<#{line_tag} class=\"#{line_class}\"#{attributes.fetch(kind, "")}>#{text}</#{line_tag}>"
          kind == 'control-wrapper' ? "<div role=\"button\">#{line}</div>" : line
        end.join
        editor_class = legacy ? 'CodeMirror' : 'cm-editor'
        content_class = legacy ? 'CodeMirror-code' : 'cm-content'
        "<div class=\"#{editor_class}\"><div class=\"#{content_class}\">#{lines}</div></div>"
      end
    end.join
    observe_boundaries(content, profile: true) do |native, payload, _source_programs|
      [native, boundary_markdown_document(payload.fetch('markdown'))].each do |document|
        expect(document.css('pre').map(&:text)).to eq(expected_programs)
        document.css('pre code').each_with_index do |code, index|
          target = code.at_css("#editor-line-#{index}")
          expect(target).not_to be_nil
          preceding = target.xpath('preceding-sibling::node()').map(&:text).join
          expect(preceding.encode(Encoding::UTF_16LE).bytesize / 2).to eq(expected_offsets[index])
          reference = code.at_css('a[href]')
          expect(code.css('a[href]').map { |node| [node['href'], node.text] }).to eq([[destination, 'run()']])
          expect(reference.xpath('preceding-sibling::node()').map(&:text).join).to eq(preceding)
        end
      end
      [payload.fetch('html'), payload.fetch('markdown')].each do |value|
        expect(value).not_to include('UNPUBLISHED_EDITOR_LINE_304')
      end
    end
  end

  it 'does not publish editor controls as prose when every authored line is excluded' do
    content = [false, true].map do |legacy|
      line_tag = legacy ? 'pre' : 'div'
      line_class = legacy ? 'CodeMirror-line' : 'cm-line'
      editor_class = legacy ? 'CodeMirror' : 'cm-editor'
      content_class = legacy ? 'CodeMirror-code' : 'cm-content'
      control = "<#{line_tag} class=\"#{line_class}\" role=\"button\">" \
        '<a id="unpublished-editor-target" name="unpublished-editor-target"></a>' \
        "UNPUBLISHED_EDITOR_ONLY_304</#{line_tag}>"
      "<div class=\"#{editor_class}\"><div class=\"#{content_class}\">#{control}</div></div>"
    end.join
    program = "\nrun()\n\n"
    content += "<pre><code>#{program}</code></pre>"
    observe_boundaries(content, profile: true) do |native, payload, _source_programs|
      expect(native.css('pre').map(&:text).reject(&:empty?)).to eq([program])
      expect(complete_fenced_programs(payload.fetch('markdown'))).to eq([program])
      [payload.fetch('html'), payload.fetch('markdown')].each do |value|
        expect(value).not_to include('UNPUBLISHED_EDITOR_ONLY_304', 'unpublished-editor-target')
      end
    end
  end

  it 'retains ordinary editor content when no authored line elements exist' do
    destination = 'https://reference.example.test/operation?edition=full&view=text#report'
    content = [false, true].map do |legacy|
      editor_class = legacy ? 'CodeMirror' : 'cm-editor'
      content_class = legacy ? 'CodeMirror-code' : 'cm-content'
      "<div class=\"#{editor_class}\"><div class=\"#{content_class}\">" \
        '<p>Published editor notes remain ordinary article content without materialized program lines. ' \
        "<a href=\"#{CGI.escapeHTML(destination)}\">Complete editor reference</a></p></div></div>"
    end.join
    observe_boundaries(content, profile: true) do |native, payload, _source_programs|
      [native, boundary_markdown_document(payload.fetch('markdown'))].each do |document|
        expect(document.text.scan('Published editor notes')).to eq(['Published editor notes', 'Published editor notes'])
        references = document.css('a[href]').select { |node| node['href'] == destination }
        expect(references.map(&:text)).to eq(['Complete editor reference', 'Complete editor reference'])
      end
    end
  end
end
