require 'spec_helper'

RSpec.describe 'Cited external reference lists' do
  include_context 'extractor integration helpers'

  it 'retains a cited dataset mirror list in Markdown' do
    html = <<~HTML
      <!doctype html><html><head><title>Dataset report</title>
      <script type="application/ld+json">
      {"@type":"Dataset","url":"https://dataset.example/report","sameAs":[
        "https://doi.org/10.5281/zenodo.21346096","https://one.example/data",
        "https://two.example/data","https://three.example/data",
        "https://four.example/data","https://five.example/data"]}
      </script></head><body><main>
      <h1>Dataset report</h1>
      <p>This detailed public dataset documents the full collection and explains the methods
      used for gathering and publishing independently verified historical observations.</p>
      <h2>Mirrors and DOI</h2><ul>
      <li><a href="https://doi.org/10.5281/zenodo.21346096">Zenodo</a></li>
      <li><a href="https://one.example/data">One</a></li><li><a href="https://two.example/data">Two</a></li>
      <li><a href="https://three.example/data">Three</a></li><li><a href="https://four.example/data">Four</a></li>
      <li><a href="https://five.example/data">Five</a></li></ul>
      <h2>Citing this dataset</h2><p>Dataset report. https://doi.org/10.5281/zenodo.21346096</p>
      <p>The complete dataset is publicly available with additional documentation and
      independent context for researchers and readers throughout the community.</p>
      </main></body></html>
    HTML
    with_url_page('https://dataset.example/report', html) do |page|
      before = page.evaluate('document.body.innerHTML')
      payload = extract_payload(page)
      expect(payload.fetch('markdown')).to include('https://doi.org/10.5281/zenodo.21346096',
                                                   'https://one.example/data', 'https://five.example/data')
      expect(page.evaluate('document.body.innerHTML')).to eq(before)
    end
  end

  it 'requires a matching citation outside navigation and controls' do
    directory = File.expand_path('../../../websieve', __dir__)
    script = File.readlines(File.join(directory, 'manifest.txt'), chomp: true)
                 .reject { |line| line.empty? || line.start_with?('#') }
                 .map { |line| File.read(File.join(directory, line)) }.join("\n")
    raise 'unexpected extraction boundary' unless script.scan('})(window);').length == 1

    script = script.sub('})(window);', <<~JS)
      global.referenceListProof = function(html) {
        var holder = document.createElement('div');
        holder.innerHTML = html;
        return citedExternalReferenceList(holder.querySelector('ul'));
      };
      })(window);
    JS
    list = '<h2>Sources</h2><ul><li><a href="https://doi.org/10.5281/example">DOI</a></li></ul>'
    citation = '<h2>Citation</h2><p>Dataset reference: https://doi.org/10.5281/example</p>'
    source = <<~HTML
      <!doctype html><html><head><script type="application/ld+json">
      {"@type":"Dataset","url":"https://dataset.example/report",
       "sameAs":["https://doi.org/10.5281/example"]}
      </script></head><body><main>#{list}#{citation}</main></body></html>
    HTML
    with_url_page('https://dataset.example/report', source) do |page|
      page.evaluate(script)
      expect(page.evaluate_func('(html) => referenceListProof(html)', list + citation)).to be(true)
      expect(page.evaluate_func('(html) => referenceListProof(html)', list + citation.sub('example', 'different'))).to be(false)
      expect(page.evaluate_func('(html) => referenceListProof(html)', "<nav>#{list}#{citation}</nav>")).to be(false)
      expect(page.evaluate_func('(html) => referenceListProof(html)', list.sub('https://doi.org', 'javascript://doi.org') + citation)).to be(false)
      expect(page.evaluate_func('(html) => referenceListProof(html)', "#{list}<p><button>https://doi.org/10.5281/example</button></p>")).to be(false)
      expect(page.evaluate_func('(html) => referenceListProof(html)', list + citation.sub('example', 'example-other'))).to be(false)
      expect(page.evaluate_func('(html) => referenceListProof(html)', list + citation.sub('<p>', '<p hidden>'))).to be(false)
      expect(page.evaluate_func('(html) => referenceListProof(html)', "#{list}<p><span hidden>https://doi.org/10.5281/example</span></p>")).to be(false)
      expect(page.evaluate_func('(html) => referenceListProof(html)', list.sub('<ul>', '<ul hidden>') + citation)).to be(false)
      unrelated = list.sub('</ul>', '<li><a href="https://unrelated.example/navigation">Navigation</a></li></ul>')
      expect(page.evaluate_func('(html) => referenceListProof(html)', unrelated + citation)).to be(false)
      altered = list.sub('</li>', ' — unrelated navigation</li>')
      expect(page.evaluate_func('(html) => referenceListProof(html)', altered + citation)).to be(false)
      page.evaluate('document.querySelector("main p").textContent = "Different source prose"')
      expect(page.evaluate_func('(html) => referenceListProof(html)', list + citation)).to be(false)
      page.evaluate('document.querySelector("main p").textContent = "Dataset reference: https://doi.org/10.5281/example"')
      page.evaluate('document.querySelector("main p").style.visibility = "hidden"')
      expect(page.evaluate_func('(html) => referenceListProof(html)', list + citation)).to be(false)
      page.evaluate('document.querySelector("main p").style.visibility = ""')
      page.evaluate('document.querySelector("main p").outerHTML = "<div>Dataset reference: https://doi.org/10.5281/example</div>"')
      expect(page.evaluate_func('(html) => referenceListProof(html)', list + citation)).to be(true)
      page.evaluate('document.querySelector("main > div").innerHTML = "<nav>Dataset reference: https://doi.org/10.5281/example</nav>"')
      expect(page.evaluate_func('(html) => referenceListProof(html)', list + citation)).to be(false)
      page.evaluate('document.querySelector("main > div").textContent = "Dataset reference: https://doi.org/10.5281/example"')
      page.evaluate("document.querySelector('main li').insertAdjacentHTML('beforeend', '<span hidden>secret</span>')")
      hidden = list.sub('</li>', '<span hidden>secret</span></li>')
      expect(page.evaluate_func('(html) => referenceListProof(html)', hidden + citation)).to be(false)
      page.evaluate("document.querySelector('main li span').remove()")
      page.evaluate("document.body.insertAdjacentHTML('beforeend', #{"<nav>#{list}</nav>".to_json})")
      expect(page.evaluate_func('(html) => referenceListProof(html)', list + citation)).to be(false)
      page.evaluate('document.querySelector("body > nav").remove()')
      page.evaluate("document.querySelector('main').insertAdjacentHTML('beforeend', #{list.to_json})")
      expect(page.evaluate_func('(html) => referenceListProof(html)', list + citation)).to be(false)
    end
  end
end
