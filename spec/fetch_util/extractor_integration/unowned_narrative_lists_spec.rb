# frozen_string_literal: true

require 'spec_helper'
require 'support/extractor_integration_helpers'
require 'nokogiri'
require 'cgi'

RSpec.describe 'Complete unowned narrative lists' do
  include_context 'extractor integration helpers'

  def narrative_list_readings
    [
      'Keep independent drafts on the original server.',
      'Publish the complete sequence in source order.',
      'Retain every authored detail in each entry.',
      'Keep repeated observations as separate records.',
      'Move the archive without changing its contents.'
    ]
  end

  def narrative_list_document(content:, program: nil)
    features = ['Private Notes', 'Complete Archive', 'Published Reports', 'Source Records', 'Independent Copies'].map do |name|
      <<~HTML
        <article class="feature-card">
          <h3><a href="https://manual.example.test/library/#{name.downcase.tr(" ", "-")}?edition=full&amp;view=text#record">#{name}</a></h3>
          <p>#{name} keeps complete independent material and original observations on the reader's own server.</p>
        </article>
      HTML
    end.join
    literal = program ? "<pre><code class=\"language-html\">#{CGI.escapeHTML(program)}</code></pre>" : ''
    <<~HTML
      <html><head><title>Independent Notebook</title></head><body><main>
        <section class="hero"><h1>Keep an independent notebook</h1>
          <p>Keep complete notes, publish original observations and retain every source-owned detail on your own server.</p>
          <a href="/install?edition=full&amp;view=text#instructions">Installation instructions</a>
        </section>
        <section class="principles"><h2>Working principles</h2>#{content}</section>
        <section class="features"><div class="feature-grid">#{features}</div></section>
        #{literal}
      </main></body></html>
    HTML
  end

  def observe_narrative_lists(html)
    with_url_page('https://notebook.example.test/', html) do |page|
      before = page.evaluate('document.body.outerHTML')
      payload = extract(page)
      expect(page.evaluate('document.body.outerHTML')).to eq(before)
      native = Nokogiri::HTML5.fragment(payload.fetch('html'))
      expect(payload.fetch('contentType')).to eq('list')
      expect(native.css('h3').map(&:text)).to eq(
        ['Private Notes', 'Complete Archive', 'Published Reports', 'Source Records', 'Independent Copies']
      )
      expect(payload.fetch('markdown')).to include(
        'Private Notes', 'Complete Archive', 'Published Reports', 'Source Records', 'Independent Copies'
      )
      yield native, payload
    end
  end

  it 'retains authored narrative lists on pages without a main landmark' do
    list = <<~HTML
      <ul id="instructions">
        <li>Define independent bytecode instructions and their complete operands.</li>
        <li>Build a virtual machine that executes every compiled instruction.</li>
      </ul>
      <nav><ul><li>Forbidden navigation choice</li><li>Forbidden navigation detail</li></ul></nav>
      <ul role="listbox"><li>Forbidden selection choice</li><li>Forbidden selection detail</li></ul>
    HTML
    document = narrative_list_document(content: list).sub('<body><main>', '<body>').sub('</main></body>', '</body>')
    document = document.sub('<section class="features"><div class="feature-grid">', '')
                       .sub('</div></section>', '')
    observe_narrative_lists(document) do |native, payload|
      expect(native.css('ul#instructions > li').length).to eq(2), payload.fetch('html')
      expect(payload.fetch('markdown')).to include(
        'Define independent bytecode instructions', 'Build a virtual machine'
      )
      expect(payload.fetch('markdown')).not_to include('Forbidden navigation', 'Forbidden selection')
    end
  end

  it 'retains every complete item of an ordinary authored ordered list' do
    list = "<ol id=\"principles\">#{narrative_list_readings.map { |text| "<li><span>#{text}</span></li>" }.join}</ol>"
    observe_narrative_lists(narrative_list_document(content: list)) do |native, payload|
      expect(native.css('ol#principles > li').map(&:text)).to eq(narrative_list_readings)
      narrative_list_readings.each { |text| expect(payload.fetch('markdown')).to include(text) }
      expect(payload.fetch('markdown').lines.grep(/^\d+\. /).map { |line| line.sub(/^\d+\. /, '').strip }).to eq(narrative_list_readings)
    end
  end

  it 'keeps a complete nested unordered list and its rich inline material' do
    list = <<~HTML
      <ul id="nested-principles">
        <li><strong>Important direction</strong> remains complete.
          <ul><li><em>Careful detail</em> stays in order.</li><li>Use <code>retain_complete_record()</code> literally.</li></ul>
        </li>
        <li>The independent final observation remains.</li>
      </ul>
    HTML
    observe_narrative_lists(narrative_list_document(content: list)) do |native, payload|
      expect(native.css('ul#nested-principles li').length).to eq(4)
      expect(payload.fetch('markdown')).to include(
        '**Important direction**', '_Careful detail_', '`retain_complete_record()`',
        'The independent final observation remains.'
      )
      expect(payload.fetch('markdown').index('Important direction')).to be < payload.fetch('markdown').index('Careful detail')
      expect(payload.fetch('markdown').index('Careful detail')).to be < payload.fetch('markdown').index('independent final observation')
    end
  end

  it 'preserves independent equal list entries without text deduplication' do
    reading = 'An independently authored repeated observation remains complete.'
    list = "<ul id=\"independent-principles\"><li>#{reading}</li><li>#{reading}</li></ul>"
    observe_narrative_lists(narrative_list_document(content: list)) do |native, payload|
      expect(native.css('ul#independent-principles > li').map(&:text)).to eq([reading, reading])
      expect(payload.fetch('markdown').scan(reading).length).to eq(2)
    end
  end

  it 'keeps genuine navigation and selection interfaces outside narrative-list material' do
    content = <<~HTML
      <nav><ul><li>Forbidden navigation selection</li><li>Forbidden navigation setting</li></ul></nav>
      <ul role="listbox"><li role="option">Forbidden selected option</li><li role="option">Forbidden second option</li></ul>
    HTML
    observe_narrative_lists(narrative_list_document(content: content)) do |_native, payload|
      expect(payload.fetch('markdown')).not_to include('Forbidden navigation', 'Forbidden selected option', 'Forbidden second option')
    end
  end

  it 'excludes positively hidden and closed-body lists from readable Markdown' do
    content = <<~HTML
      <ul style="display:none"><li>Hidden narrative instruction</li><li>Hidden narrative detail</li></ul>
      <details><summary>Ordinary disclosure summary</summary><ol><li>Closed narrative instruction</li><li>Closed narrative detail</li></ol></details>
    HTML
    observe_narrative_lists(narrative_list_document(content: content)) do |_native, payload|
      expect(payload.fetch('markdown')).not_to include('Hidden narrative', 'Closed narrative')
    end
  end

  it 'retains a whole literal list program without admitting it as a physical list' do
    program = "<ol>\n  <li>literal_collection_instruction()</li>\n</ol>"
    observe_narrative_lists(narrative_list_document(content: '', program: program)) do |native, payload|
      expect(native.css('ol, ul')).to be_empty
      expect(native.at_css('pre code').text).to eq(program)
      expect(payload.fetch('markdown')).to include("```\n#{program}\n```")
      expect(payload.fetch('markdown').scan('literal_collection_instruction()').length).to eq(1)
    end
  end

  it 'keeps a source ordered-list start and complete rich resource destinations' do
    list = <<~HTML
      <ol start="4">
        <li>Read <a href="#record"><strong>Complete notes</strong></a> first.</li>
        <li>Inspect <img src="/diagram.png?edition=full&amp;size=large#image" alt="Complete source diagram"> next.</li>
      </ol>
    HTML
    observe_narrative_lists(narrative_list_document(content: list)) do |native, payload|
      expect(native.at_css('ol')['start']).to eq('4')
      expect(payload.fetch('markdown').lines.grep(/^\d+\. /).map { |line| line[/^\d+/].to_i }).to eq([4, 5])
      expect(payload.fetch('markdown')).to include(
        '**Complete notes**', 'https://notebook.example.test/#record',
        'https://notebook.example.test/diagram.png?edition=full&size=large#image'
      )
      expect(payload.fetch('markdown').index('Working principles')).to be < payload.fetch('markdown').index(/^4\.\s+Read/)
      expect(payload.fetch('markdown').index(/^5\.\s+Inspect/)).to be < payload.fetch('markdown').index('Private Notes')
    end
  end

  it 'preserves every visible peer while excluding a positively hidden list item' do
    list = <<~HTML
      <ol>
        <li>Visible independent first observation.</li>
        <li style="display:none">Hidden independent observation.</li>
        <li>Visible independent final observation.</li>
      </ol>
    HTML
    observe_narrative_lists(narrative_list_document(content: list)) do |_native, payload|
      expect(payload.fetch('markdown').lines.grep(/^\d+\. /).map { |line| line.sub(/^\d+\. /, '').strip }).to eq(
        ['Visible independent first observation.', 'Visible independent final observation.']
      )
      expect(payload.fetch('markdown')).not_to include('Hidden independent observation.')
    end
  end

  it 'keeps original event, focus and ARIA controls outside narrative-list admission' do
    content = <<~HTML
      <ul tabindex="0"><li>Forbidden focus instruction.</li><li>Forbidden focus detail.</li></ul>
      <ul><li onclick="void(0)">Forbidden event instruction.</li><li>Forbidden event detail.</li></ul>
      <ul aria-controls="selection-panel"><li>Forbidden ARIA instruction.</li><li>Forbidden ARIA detail.</li></ul>
    HTML
    observe_narrative_lists(narrative_list_document(content: content)) do |_native, payload|
      expect(payload.fetch('markdown')).not_to include('Forbidden focus', 'Forbidden event', 'Forbidden ARIA')
    end
  end

  it 'does not independently duplicate a list inside an already selected record' do
    reading = 'A complete observation owned by the selected feature record.'
    document = narrative_list_document(content: '')
    document = document.sub(
      "<article class=\"feature-card\">",
      "<article class=\"feature-card\"><ul><li>#{reading}</li><li>Its separate feature-owned detail.</li></ul>"
    )
    observe_narrative_lists(document) do |native, payload|
      expect(native.css('article.feature-card ul li').map(&:text)).to eq([reading, 'Its separate feature-owned detail.'])
      expect(payload.fetch('markdown').scan(reading).length).to be <= 1
    end
  end

  it 'renders a complete program owned by a list exactly once' do
    program = 'literal_list_program()'
    list = "<ol><li>Keep the complete program.<pre><code>#{program}</code></pre></li><li>Keep the final observation.</li></ol>"
    observe_narrative_lists(narrative_list_document(content: list)) do |native, payload|
      expect(native.at_css('ol pre code').text).to eq(program)
      expect(payload.fetch('markdown')).to match(/```[^\n]*\n\s*literal_list_program\(\)\n\s*```/)
      expect(payload.fetch('markdown').scan(program).length).to eq(1)
      expect(payload.fetch('markdown')).to include('Keep the final observation.')
    end
  end
  it 'retains distinct linked curriculum cards including short and fragment titles' do
    list = <<~HTML
      <ul class="cards">
        <li><p><a href="/thinking.html">Critical Thinking 101</a></p><p>Check what you believe before acting on it.</p></li>
        <li><p><a href="/careers.html">Careers</a></p><p>Learn about the profession for the first time.</p></li>
        <li><p><a href="/careers.html#how-to-start">How to start</a></p><p>Read what employers look for when starting out.</p></li>
      </ul>
    HTML
    document = narrative_list_document(content: list).sub(
      '<section class="principles">',
      '<p><a href="/thinking.html">Start with Critical Thinking 101</a></p><section class="principles">'
    )
    observe_narrative_lists(document) do |_native, payload|
      markdown = payload.fetch('markdown')
      expect(markdown).to include('Careers', 'Learn about the profession for the first time.',
                                  'https://notebook.example.test/careers.html#how-to-start')
      expect(markdown.index('Critical Thinking 101', markdown.index('Working principles'))).to be < markdown.index('Careers')
      expect(markdown.index('Careers')).to be < markdown.index('How to start')
      expect(markdown.scan('Learn about the profession for the first time.').length).to eq(1)
    end
  end

  it 'retains source-shaped curriculum cards alongside a separate same-destination action' do
    document = <<~HTML
      <html><head><title>Learning curriculum</title></head><body><main>
        <section><h1>Learn reliability-minded engineering</h1>
          <p>A complete independent curriculum provides material for engineers who build and run reliable systems.</p>
          <ul class="actions simple"><li><p><a href="/thinking.html">Start with Critical Thinking 101</a></p></li></ul>
          <section><h2>Where to start</h2>
            <p>Operations engineers work with computer systems and reliable infrastructure.</p>
            <ul class="cards">
              <li><p><a href="/thinking.html">Critical Thinking 101</a></p><p>Check what you believe before acting on it.</p></li>
              <li><p><a href="/careers.html">Careers</a></p><p>Learn about the profession for the first time.</p></li>
              <li><p><a href="/careers.html#how-to-start">How to start</a></p><p>Read what employers look for when starting out.</p></li>
            </ul>
          </section>
          <section><h2>The curriculum</h2><p>Work through a track or choose a topic.</p>
            <ul class="legend"><li><p>101</p></li><li><p>201</p></li><li><p>301</p></li></ul>
            <div class="tracks">
              <div class="toctree-wrapper compound"><p class="caption" role="heading">Foundations</p><ul>
                <li class="toctree-l1"><a href="/intro">Introduction to engineering</a></li>
                <li class="toctree-l1"><a href="/systems">Systems fundamentals</a></li>
                <li class="toctree-l1"><a href="/practice">Engineering practice</a></li>
              </ul></div>
              <div class="toctree-wrapper compound"><p class="caption" role="heading">Security and identity</p><ul>
                <li class="toctree-l1"><a href="/security">Security fundamentals</a></li>
                <li class="toctree-l1"><a href="/identity">Identity management</a></li>
                <li class="toctree-l1"><a href="/privacy">Privacy engineering</a></li>
                <li class="toctree-l1"><a href="/careers.html">Careers in Operations</a></li>
                <li class="toctree-l1"><a href="/security#advanced">Advanced security</a></li>
              </ul></div>
            </div>
          </section>
          <section><h2>Written by volunteers</h2><p>Read the guidelines and contribute to the project.</p>
            <ul><li><p><a href="/contribute">Contribute to the curriculum</a></p></li>
            <li><p><a href="/style">Read the style guide</a></p></li></ul>
          </section>
        </section>
      </main></body></html>
    HTML
    with_url_page('https://notebook.example.test/', document) do |page|
      before = page.evaluate('document.body.outerHTML')
      result = extract(page)
      markdown = result.fetch('markdown')
      expect(page.evaluate('document.body.outerHTML')).to eq(before)
      expect(markdown).to include('Careers', 'Learn about the profession for the first time.',
                                  'https://notebook.example.test/careers.html#how-to-start')
      expect(markdown.scan('[Careers](https://notebook.example.test/careers.html)').length).to eq(1)
      expect(markdown.scan('Learn about the profession for the first time.').length).to eq(1)
      expect(markdown.index('Critical Thinking 101', markdown.index('Where to start'))).to be < markdown.index('Careers')
      expect(markdown.index('Careers')).to be < markdown.index('How to start')
      expect(markdown).to include('Foundations', 'Introduction to engineering', 'Systems fundamentals',
                                  'Engineering practice', 'Security and identity', 'Security fundamentals',
                                  'Identity management', 'Privacy engineering', 'Careers in Operations',
                                  'https://notebook.example.test/security#advanced'), "#{markdown}\nHTML:\n#{result.fetch("html")}"
    end
  end

  it 'keeps genuine navigation and selection interfaces outside narrative-list material' do
    content = <<~HTML
      <nav><ul><li>Forbidden navigation selection</li><li>Forbidden navigation setting</li></ul></nav>
      <ul role="listbox"><li role="option">Forbidden selected option</li><li role="option">Forbidden second option</li></ul>
    HTML
    observe_narrative_lists(narrative_list_document(content: content)) do |_native, payload|
      expect(payload.fetch('markdown')).not_to include('Forbidden navigation', 'Forbidden selected option', 'Forbidden second option')
    end
  end

  it 'does not admit captioned peer lists owned by explicit navigation or controls' do
    groups = lambda do |prefix|
      %w[One Two].map do |number|
        <<~HTML
          <div class="toctree-wrapper"><p role="heading">#{prefix} #{number}</p><ul>
            <li><a href="/privacy">#{prefix} forbidden privacy</a></li>
            <li><a href="/first">#{prefix} forbidden first</a></li>
            <li><a href="/second">#{prefix} forbidden second</a></li>
          </ul></div>
        HTML
      end.join
    end
    content = <<~HTML
      <nav><section><h2>Browse the site</h2><p>Choose a site section.</p><div>#{groups.call("Navigation")}</div></section></nav>
      <section><h2>Select a setting</h2><p>Choose a setting below.</p><div role="listbox">#{groups.call("Control")}</div></section>
    HTML
    observe_narrative_lists(narrative_list_document(content: content)) do |_native, payload|
      expect(payload.fetch('markdown')).not_to include('Navigation forbidden', 'Control forbidden'), payload.fetch('markdown')
    end
  end

  it 'preserves complete independent list-based offer records in source order' do
    card = <<~HTML
      <div class="offer">
        <p>Independent edition</p>
        <ul><li>Complete independent archive.</li><li>All original observations.</li></ul>
        <p><a href="/purchase">Get this edition for $29</a></p>
      </div>
    HTML
    document = narrative_list_document(content: card + card)
               .sub('<body><main>', '<body>')
               .sub('</main></body>', '</body>')
               .sub('<section class="features"><div class="feature-grid">', '')
               .sub('</div></section>', '')
    observe_narrative_lists(document) do |_native, payload|
      markdown = payload.fetch('markdown')
      expect(markdown.scan('Independent edition').length).to eq(2), markdown
      expect(markdown.scan('Complete independent archive.').length).to eq(2)
      expect(markdown.scan('Get this edition for $29').length).to eq(2)
      expect(markdown.scan('https://notebook.example.test/purchase').length).to eq(2)
      expect(markdown.index('Independent edition')).to be < markdown.index('Complete independent archive.')
      expect(markdown.index('Complete independent archive.')).to be < markdown.index('Get this edition for $29')
    end
  end

  it 'keeps a complete list record between its surrounding source headings' do
    card = <<~HTML
      <h2>Before the edition</h2>
      <div><p>Edition label</p><ul><li>Edition first detail.</li><li>Edition second detail.</li></ul>
        <p><a href="/edition">Obtain the edition</a></p></div>
      <div><p>Second edition label</p><ul><li>Second edition first detail.</li><li>Second edition second detail.</li></ul>
        <p><a href="/second-edition">Obtain the second edition</a></p></div>
      <h2>After the edition</h2>
    HTML
    document = narrative_list_document(content: card)
               .sub('<body><main>', '<body>')
               .sub('</main></body>', '</body>')
               .sub('<section class="features"><div class="feature-grid">', '')
               .sub('</div></section>', '')
    observe_narrative_lists(document) do |_native, payload|
      markdown = payload.fetch('markdown')
      expect(markdown.index('Before the edition')).to be < markdown.index('Edition label'), markdown
      expect(markdown.index('Obtain the edition')).to be < markdown.index('After the edition'), markdown
    end
  end

  it 'retains a single list record in its source position' do
    content = <<~HTML
      <h2>Before the edition</h2>
      <div><p>Edition label</p><ul><li>Edition first detail.</li><li>Edition second detail.</li></ul>
        <p><a href="/edition">Obtain the edition</a></p></div>
      <h2>After the edition</h2>
    HTML
    document = narrative_list_document(content: content)
               .sub('<body><main>', '<body>')
               .sub('</main></body>', '</body>')
               .sub('<section class="features"><div class="feature-grid">', '')
               .sub('</div></section>', '')
    observe_narrative_lists(document) do |_native, payload|
      markdown = payload.fetch('markdown')
      expect(markdown).to include("-   Edition first detail.", 'Obtain the edition'), markdown
      expect(markdown.scan('Edition label').length).to eq(1), markdown
      expect(markdown.scan('Edition first detail.').length).to eq(1), markdown
      expect(markdown.scan('Obtain the edition').length).to eq(1), markdown
      expect(markdown.index('Before the edition')).to be < markdown.index('Edition label'), markdown
      expect(markdown.index('Obtain the edition')).to be < markdown.index('After the edition'), markdown
    end
  end

  it 'does not render list records owned by navigation or closed disclosures' do
    card = lambda do |label|
      <<~HTML
        <div><p>#{label} heading</p><ul><li>#{label} first detail</li><li>#{label} second detail</li></ul>
          <p><a href="/#{label.downcase}">#{label} action</a></p></div>
      HTML
    end
    content = "<nav>#{card.call("Navigation")}</nav><details><summary>More</summary>#{card.call("Closed")}</details>"
    document = narrative_list_document(content: content)
               .sub('<body><main>', '<body>')
               .sub('</main></body>', '</body>')
               .sub('<section class="features"><div class="feature-grid">', '')
               .sub('</div></section>', '')
    observe_narrative_lists(document) do |_native, payload|
      expect(payload.fetch('markdown')).not_to include('Navigation first detail', 'Navigation action',
                                                       'Closed first detail', 'Closed action')
    end
  end

  it 'does not promote event-controlled images or inline actions as complete list records' do
    content = <<~HTML
      <div><p>Event image heading</p><p><img src="/cover.png" onclick="void(0)" alt="Event image"></p>
        <ul><li>Event image first detail</li><li>Event image second detail</li></ul>
        <p><a href="/image">Event image action</a></p></div>
      <div><p>Event action heading</p><ul><li>Event action first detail</li><li>Event action second detail</li></ul>
        <p><a href="/action" onclick="void(0)">Event action link</a></p></div>
    HTML
    document = narrative_list_document(content: content)
               .sub('<body><main>', '<body>')
               .sub('</main></body>', '</body>')
               .sub('<section class="features"><div class="feature-grid">', '')
               .sub('</div></section>', '')
    observe_narrative_lists(document) do |_native, payload|
      markdown = payload.fetch('markdown')
      expect(markdown).not_to include('![Event image]', "-   Event image first detail", "-   Event action first detail")
    end
  end

end
