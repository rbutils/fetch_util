# frozen_string_literal: true

require "nokogiri"

RSpec.describe "FetchUtil list card metadata ownership" do
  include_context "extractor integration helpers"

  def metadata_record(number, extra: "")
    <<~HTML
      <article class="story-card">
        <h2><a href="/stories/#{number}">Independent regional report #{number}</a></h2>
        <p>Local reporting explains the evidence for regional report #{number}.</p>
        <div class="metadata">
          <div><span><a href="/author/writer-#{number}">Writer #{number}</a></span></div>
          <div class="metadata"><time datetime="2026-10-#{10 + number}">October #{10 + number}, 2026</time></div>
          #{extra}
        </div>
      </article>
    HTML
  end

  it "retains each record's visible author and date in source order" do
    records = (1..6).map { |number| metadata_record(number) }.join
    html = "<html><head><title>Regional reporting</title></head><body><main>" \
           "<h1>Regional reporting</h1>#{records}</main></body></html>"

    with_url_page("https://publisher.example/", html) do |page|
      before = page.evaluate("document.body.innerHTML")
      payload = extract_payload(page, reader_mode: false)
      markdown = payload.fetch("markdown")
      native = payload.fetch("html")

      expect(payload["contentType"]).to eq("list")
      expect(page.evaluate("document.body.innerHTML")).to eq(before)
      (1..6).each do |number|
        author_url = "https://publisher.example/author/writer-#{number}"
        expect(markdown.scan(author_url).length).to eq(1)
        expect(markdown).to include("Writer #{number}", "October #{10 + number}, 2026", "2026-10-#{10 + number}")
        expect(native).to include("Writer #{number}", "October #{10 + number}, 2026")
        expect(markdown.index("Independent regional report #{number}")).to be < markdown.index("Writer #{number}")
        expect(markdown.index("Writer #{number}")).to be < markdown.index("October #{10 + number}, 2026")
      end
    end
  end

  it "does not retain navigation, hidden material, social controls or unrelated metadata" do
    extra = <<~HTML
      <div class="social"><a href="/share/one">Share this report</a></div>
      <nav><a href="/nav/one">Navigation destination</a></nav>
      <span hidden><a href="/author/hidden">Hidden writer</a></span>
      <time hidden datetime="2020-01-01">Hidden date</time>
    HTML
    records = (1..6).map { |number| metadata_record(number, extra: number == 1 ? extra : "") }.join
    html = "<html><head><title>Regional reporting</title></head><body>" \
           "<main><h1>Regional reporting</h1><div class='metadata'>Unrelated metadata</div>" \
           "#{records}</main></body></html>"

    with_url_page("https://publisher.example/", html) do |page|
      before = page.evaluate("document.body.innerHTML")
      payload = extract_payload(page, reader_mode: false)
      expect(page.evaluate("document.body.innerHTML")).to eq(before)
      expect(payload.fetch("markdown")).to include("Writer 1", "October 11, 2026")
      aggregate_failures do
        %w[markdown html].each do |field|
          output = payload.fetch(field)
          ["/share/one", "Navigation destination", "Hidden writer", "Hidden date",
           "Unrelated metadata", "/unrelated"].each do |unwanted|
            expect(output).not_to include(unwanted), "#{field} contained #{unwanted.inspect}:\n#{output}"
          end
        end
      end
    end
  end

  it "keeps owned fields and closed Native disclosures without exposing hidden controls in Markdown" do
    extra = <<~HTML
      <nav><a href="/private/navigation">Navigation destination</a></nav>
      <div role="toolbar"><a href="/private/toolbar">Toolbar destination</a></div>
      <span hidden><a href="/author/hidden">Hidden writer</a></span>
      <details><summary></summary><a href="/private/disclosure">Closed disclosure text</a></details>
    HTML
    records = (1..6).map { |number| metadata_record(number, extra: number == 1 ? extra : "") }.join
    html = "<html><head><title>Regional reporting</title></head><body><main>" \
           "<h1>Regional reporting</h1>#{records}</main></body></html>"

    with_url_page("https://publisher.example/reports/", html) do |page|
      before = page.evaluate("document.body.innerHTML")
      payload = extract_payload(page, reader_mode: false)
      expect(page.evaluate("document.body.innerHTML")).to eq(before)
      expect(payload["contentType"]).to eq("list")
      expect(payload.fetch("html")).not_to be_empty
      disclosure = Nokogiri::HTML.fragment(payload.fetch("html")).at_css("details")
      expect(disclosure).not_to be_nil
      expect(disclosure["open"]).to be_nil
      expect(disclosure.at_css("summary")).not_to be_nil
      expect(disclosure.at_css("a")["href"]).to eq("https://publisher.example/private/disclosure")
      expect(disclosure.text).to include("Closed disclosure text")
      expect(payload.fetch("markdown")).not_to include("Closed disclosure text", "/private/disclosure")
      aggregate_failures do
        %w[markdown html].each do |field|
          output = payload.fetch(field)
          expect(output).to include("Writer 1", "October 11, 2026")
          ["/private/navigation", "/private/toolbar", "Hidden writer"].each do |unwanted|
            expect(output).not_to include(unwanted), "#{field} contained #{unwanted.inspect}:\n#{output}"
          end
        end
      end
    end
  end

  it "keeps distinct metadata occurrences in their authored order" do
    records = (1..6).map do |number|
      <<~HTML
        <article class="story-card">
          <h2><a href="/stories/#{number}">Independent regional report #{number}</a></h2>
          <p>Local reporting explains the evidence for regional report #{number}.</p>
          <div class="metadata">
            <time datetime="2026-10-#{10 + number}">October #{10 + number}, 2026</time>
            <a href="/author/writer-#{number}">Writer #{number}</a> /
            <a href="/author/writer-#{number}">Writer #{number}</a>
          </div>
        </article>
      HTML
    end.join
    html = "<html><head><title>Regional reporting</title></head><body><main>" \
           "<h1>Regional reporting</h1>#{records}</main></body></html>"

    with_url_page("https://publisher.example/", html) do |page|
      markdown = extract_payload(page, reader_mode: false).fetch("markdown")
      (1..6).each do |number|
        expect(markdown.scan("https://publisher.example/author/writer-#{number}").length).to eq(2)
        expect(markdown.index("October #{10 + number}, 2026")).to be < markdown.index("Writer #{number}")
      end
    end
  end

  it "qualifies only visible author and date fields owned by the nearest record" do
    root = File.expand_path("../../..", __dir__)
    paths = File.readlines(File.join(root, "websieve/manifest.txt"), chomp: true).reject do |line|
      line.empty? || line.start_with?("#")
    end
    source = paths.map { |path| File.read(File.join(root, "websieve", path)) }.join("\n")
    outro = File.read(File.join(root, "websieve/99_outro.js"))
    raise "source-module test boundary changed" unless source.scan(outro).size == 1

    source = source.sub(outro, <<~JS)
      window.__cardMetadataOwnership = function() {
        return Array.from(document.querySelectorAll("[data-case]"), function(node) {
          return [node.dataset.case, listOwnedCardMetadata(node)];
        });
      };
      })(window);
    JS
    author = '<a href="/author/one">Writer One</a>'
    time = '<time datetime="2026-10-15">October 15, 2026</time>'
    cases = {
      "valid" => "#{author}#{time}",
      "no_author" => time,
      "no_time" => author,
      "unknown_link" => "#{author}#{time}<a href='/sources/original'>Original source</a>",
      "unrelated_text" => "#{author}#{time}<span>Additional substantive information</span>",
      "hidden_author" => "<span hidden>#{author}</span>#{time}",
      "hidden_time" => "#{author}<span hidden>#{time}</span>",
      "nested_record" => "<article class='story-card'><h3><a href='/stories/foreign'>Foreign report</a></h3>" \
                         "<p>Foreign record summary.</p>#{author}#{time}</article>"
    }
    records = cases.map do |name, metadata|
      <<~HTML
        <article class="story-card">
          <h2><a href="/stories/#{name}">Independent report for #{name}</a></h2>
          <p>Local reporting explains this report in detail.</p>
          <div class="metadata" data-case="#{name}">#{metadata}</div>
        </article>
      HTML
    end.join
    html = "<html><head><title>Regional reporting</title></head><body><main>" \
           "<h1>Regional reporting</h1>#{records}</main></body></html>"

    with_url_page("https://publisher.example/", html) do |page|
      before = page.evaluate("document.body.innerHTML")
      page.add_script_tag(content: source)
      results = page.evaluate("window.__cardMetadataOwnership()").to_h
      expect(results).to eq(cases.keys.to_h { |name| [name, name == "valid"] })
      expect(page.evaluate("document.body.innerHTML")).to eq(before)
    end
  end
end
