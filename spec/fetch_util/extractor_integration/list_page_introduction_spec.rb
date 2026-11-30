# frozen_string_literal: true

require 'spec_helper'
require 'support/extractor_integration_helpers'

RSpec.describe 'List page introduction' do
  include_context 'extractor integration helpers'

  def introduction_probe_script
    directory = File.expand_path('../../../websieve', __dir__)
    source = File.readlines(File.join(directory, 'manifest.txt'), chomp: true)
                 .reject { |line| line.empty? || line.start_with?('#') }
                 .map { |file| File.read(File.join(directory, file)) }.join("\n")
    source.sub('})(window);', <<~JS)
      window.introductionProbe = function(readerHtml, missingMarkdown) {
        var candidate = {contentType: 'list', html: '<ul><li>Course record</li></ul>', markdown: missingMarkdown ? null : 'Course record',
          textContent: 'Course record', listExtraction: {sourceNode: document.querySelector('#record')}};
        preserveSourceOwnedListIntroduction({readerMode: true, html: readerHtml}, candidate);
        return {html: candidate.html, markdown: deferredListFinalizationMarkdown(candidate, {}, candidate.markdown || 'Course record')};
      };
      })(window);
    JS
  end

  it 'preserves only source introductions independently witnessed by the reader' do
    html = <<~HTML
      <main><section><img src="/cover.png"><div><h1>Learning path</h1>
      <p>Published introduction.</p><span>Course count</span></div>
      <button>Start learning</button></section><div></div>
      <section><div id="record">Course record</div></section></main>
    HTML
    with_url_page('https://example.test/learn/path', html) do |page|
      page.add_script_tag(content: introduction_probe_script)
      before = page.evaluate('document.body.outerHTML')
      reader = '<h1>Learning path</h1><p>Published introduction.</p>'
      result = page.evaluate("introductionProbe(#{reader.to_json})")
      expect(result.fetch('html')).to include('Learning path', 'Published introduction.', 'Course record')
      expect(result.fetch('html')).not_to include('Start learning', 'Course count', '/cover.png')
      expect(page.evaluate("introductionProbe(#{reader.to_json}, true)").fetch('markdown'))
        .to include('Published introduction.', 'Course record')
      expect(page.evaluate("introductionProbe(#{"<h1>Learning path</h1>".to_json})").fetch('html'))
        .to eq('<ul><li>Course record</li></ul>')
      page.evaluate("document.querySelector('p').style.display = 'none'")
      expect(page.evaluate("introductionProbe(#{reader.to_json})").fetch('html'))
        .to eq('<ul><li>Course record</li></ul>')
      page.evaluate("document.querySelector('p').style.display = ''")
      page.evaluate("document.querySelector('p').removeAttribute('style')")
      page.evaluate("document.querySelector('section').insertAdjacentHTML('afterend', '<nav>Unrelated navigation</nav>')")
      expect(page.evaluate("introductionProbe(#{reader.to_json})").fetch('html'))
        .to eq('<ul><li>Course record</li></ul>')
      page.evaluate("document.querySelector('nav').remove()")
      page.evaluate("document.querySelector('p').insertAdjacentHTML('beforeend', '<a href=\"/offer\">Offer</a>')")
      expect(page.evaluate("introductionProbe(#{reader.to_json})").fetch('html'))
        .to eq('<ul><li>Course record</li></ul>')
      page.evaluate("document.querySelector('p a').remove()")
      page.evaluate("document.querySelector('p').style.visibility = 'hidden'")
      expect(page.evaluate("introductionProbe(#{reader.to_json})").fetch('html'))
        .to eq('<ul><li>Course record</li></ul>')
      page.evaluate("document.querySelector('p').removeAttribute('style')")
      page.evaluate("document.querySelector('h1').parentElement.outerHTML = '<aside><div><h1>Learning path</h1><p>Published introduction.</p></div></aside>'")
      expect(page.evaluate("introductionProbe(#{reader.to_json})").fetch('html'))
        .to eq('<ul><li>Course record</li></ul>')
      page.evaluate("document.querySelector('aside').outerHTML = '<div><h1>Learning path</h1>\\n<p>Published introduction.</p><span>Course count</span></div>'")
      page.evaluate("document.querySelectorAll('[style=\"\"]').forEach(node => node.removeAttribute('style'))")
      expect(page.evaluate('document.body.outerHTML')).to eq(before)
    end
  end

  it 'retains a page introduction and every selected course record without changing the source' do
    links = (1..24).map do |number|
      %(<li><a href="/lessons/#{number}">Lesson #{number} with practical exercises</a></li>)
    end.join
    html = <<~HTML
      <html><head><title>Learn example</title></head><body><main><div>
      <section><div><h1>Learn example</h1>
      <p>Learn this subject with a structured path designed for beginners and practical projects.</p></div></section>
      <div></div><section><div><div class="course-item">
      <h2>First course</h2><p>This course contains practical lessons.</p><ul>#{links}</ul>
      </div></div></section></div></main></body></html>
    HTML
    with_url_page('https://example.test/learn/example', html) do |page|
      before = page.evaluate('document.body.innerHTML')
      result = extract(page)
      expect(result.fetch('markdown')).to include('Learn example', 'structured path', 'Lesson 24')
      expect(result.fetch('html')).to include('Learn example', 'structured path', '/lessons/24')
      expect(page.evaluate('document.body.innerHTML')).to eq(before)
    end
  end
end
