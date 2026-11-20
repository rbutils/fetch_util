# frozen_string_literal: true

require "json"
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

  it "retains visible social-named author and date fields with their own article records" do
    controls = <<~HTML
      <div class="social-share"><a href="/share/one">Share this report</a></div>
      <div class="social-author" hidden><a class="social-author__name" href="/u/hidden">Hidden writer</a></div>
      <div class="social-date" hidden><span>Jan 01, 2020</span></div>
      <div class="advertisement">
        <div class="social-author"><a class="social-author__name" href="/u/advert">Advert writer</a></div>
      </div>
      <div class="social-author" data-testid="share">
        <a class="social-author__name" href="/u/share">Share writer</a>
      </div>
    HTML
    records = (1..6).map do |number|
      <<~HTML
        <article class="story-card">
          <h2><a href="/stories/#{number}">Independent regional report #{number}</a></h2>
          <p>Local reporting explains the evidence for regional report #{number}.</p>
          <div class="social-author"><a class="social-author__name" href="/u/writer-#{number}">Writer #{number}</a></div>
          <div class="social-date"><span class="social-date__text">Oct 0#{number}, 2026</span></div>
          #{controls if number == 1}
        </article>
      HTML
    end.join
    html = "<html><head><title>Regional reporting</title></head><body><main>" \
           "<h1>Regional reporting</h1>#{records}</main></body></html>"

    with_url_page("https://publisher.example/", html) do |page|
      before = page.evaluate("document.body.innerHTML")
      payload = extract_payload(page, reader_mode: false)
      expect(page.evaluate("document.body.innerHTML")).to eq(before)
      expect(payload["contentType"]).to eq("list")
      markdown = payload.fetch("markdown")
      native = payload.fetch("html")
      aggregate_failures do
        (1..6).each do |number|
          author_url = "https://publisher.example/u/writer-#{number}"
          [markdown, native].each do |output|
            expect(output).to include("Writer #{number}", "Oct 0#{number}, 2026", author_url)
            expect(output.index("Independent regional report #{number}")).to be < output.index("Writer #{number}")
            expect(output.index("Writer #{number}")).to be < output.index("Oct 0#{number}, 2026")
          end
          expect(markdown.scan(author_url).length).to eq(1)
        end
        [markdown, native].each do |output|
          expect(output).not_to include("/share/one", "Hidden writer", "Jan 01, 2020",
                                        "Advert writer", "Share writer")
        end
      end
    end
  end

  it "keeps metadata alongside headline-only records in a nested publication layout" do
    records = (1..9).map do |number|
      date = number.even? ? "Oct 0#{number}, 2026" : "0#{number} Oct, 2026"
      <<~HTML
        <article class="clearfix image-article">
          <div class="row"><div class="column">
            <div class="widget__head">
              <a href="/stories/#{number}" aria-label="Independent regional report #{number}">
                <img src="data:image/svg+xml,%3Csvg%20xmlns='http://www.w3.org/2000/svg'/%3E" alt="">
              </a>
            </div>
            <div class="widget__body">
              <a class="widget__section" href="/topics/reporting">Reporting</a>
              <h2 class="widget__headline">
                <a class="widget__headline-text" href="/stories/#{number}">Independent regional report #{number}</a>
              </h2>
              <div class="social-author clearfix">
                <div class="social-author__avatar" hidden>Hidden avatar</div>
                <a class="social-author__name" href="/u/writer-#{number}">Writer #{number}</a>
              </div>
              <div class="social-date"><span class="social-date__text">#{date}</span></div>
            </div>
          </div></div>
        </article>
      HTML
    end.join
    html = "<html><head><title>Regional reporting</title></head><body><main>" \
           "<h1>Regional reporting</h1><div class='postslist'>#{records}</div></main></body></html>"

    with_url_page("https://publisher.example/", html) do |page|
      before = page.evaluate("document.body.innerHTML")
      payload = extract_payload(page, reader_mode: false)
      expect(page.evaluate("document.body.innerHTML")).to eq(before)
      expect(payload["contentType"]).to eq("list")
      markdown = payload.fetch("markdown")
      native = Nokogiri::HTML.fragment(payload.fetch("html"))

      aggregate_failures do
        (1..9).each do |number|
          date = number.even? ? "Oct 0#{number}, 2026" : "0#{number} Oct, 2026"
          title_url = "https://publisher.example/stories/#{number}"
          author_url = "https://publisher.example/u/writer-#{number}"
          line = markdown.lines.find { |entry| entry.include?(title_url) }
          expect(line).to include("Independent regional report #{number}", "Writer #{number}",
                                  author_url, date)
          expect(line.index("Independent regional report #{number}")).to be < line.index("Writer #{number}")
          expect(line.index("Writer #{number}")).to be < line.index(date)
          expect(markdown.scan(author_url).length).to eq(1)

          article = native.css("article").find { |node| node.at_css("a[href='#{title_url}']") }
          expect(article).not_to be_nil
          expect(article.at_css(".social-author a")["href"]).to eq(author_url)
          expect(article.at_css(".social-author").text).to include("Writer #{number}")
          expect(article.at_css(".social-date").text).to include(date)
        end
        expect(markdown).not_to include("Hidden avatar")
      end
    end
  end

  it "does not attach foreign or separately selected social fields to a headline" do
    root = File.expand_path("../../..", __dir__)
    paths = File.readlines(File.join(root, "websieve/manifest.txt"), chomp: true).reject do |line|
      line.empty? || line.start_with?("#")
    end
    source = paths.map { |path| File.read(File.join(root, "websieve", path)) }.join("\n")
    outro = File.read(File.join(root, "websieve/99_outro.js"))
    raise "source-module test boundary changed" unless source.scan(outro).size == 1

    source = source.sub(outro, <<~JS)
      window.__socialHeadlineMetadata = function() {
        return Array.from(document.querySelectorAll("[data-case]"), function(article) {
          const headline = article.querySelector("h2 a");
          const selected = article.querySelector("[data-selected]");
          const sources = new WeakSet(selected ? [headline, selected] : [headline]);
          const item = { card: headline, sourceNode: headline, url: headline.href };
          const metadata = socialRecordHeadlineMetadata(item, sources);
          return [article.dataset.case, metadata && metadata.values];
        });
      };
      })(window);
    JS
    author = '<div class="social-author"><a class="social-author__name" href="/u/writer">Writer One</a></div>'
    date = '<div class="social-date"><span class="social-date__text">Oct 01, 2026</span></div>'
    headline = '<h2><a href="/stories/one">Independent regional report one</a></h2>'
    nested = "<article><h3><a href='/stories/nested'>Nested foreign report</a></h3>#{author}#{date}</article>"
    cases = {
      "valid" => "#{headline}#{author}#{date}",
      "date_first" => "#{headline}#{date}#{author}",
      "hidden" => "#{headline}<div hidden>#{author}#{date}</div>",
      "navigation" => "#{headline}<nav>#{author}#{date}</nav>",
      "advertising" => "#{headline}<div class='advertisement'>#{author}#{date}</div>",
      "sharing" => "#{headline}<div class='share-action'>#{author}#{date}</div>",
      "nested" => "#{headline}#{nested}",
      "second_headline" => "#{headline}#{author}#{date}<h3><a href='/stories/two'>Second independent report</a></h3>",
      "selected_author" => "#{headline}<div class='social-author'><a data-selected " \
                           "class='social-author__name' href='/u/writer'>Writer One</a></div>#{date}",
      "selected_heading" => "#{headline}<h3><a data-selected href='/stories/two'>Second independent report</a></h3>" \
                            "#{author}#{date}",
      "earlier_field" => "#{date}#{headline}#{author}",
      "same_destination" => "#{headline}<div class='social-author'><a class='social-author__name' " \
                            "href='/stories/one'>Writer One</a></div>",
      "action_link" => "#{headline}<div class='social-author'><a class='social-author__name' " \
                       "href='/u/writer' aria-controls='share'>Writer One</a></div>",
      "invalid_date" => "#{headline}<div class='social-date'>Share this report</div>",
      "non_metadata" => "#{headline}<div class='social-author'><a class='social-author__name' " \
                        "href='/u/writer'>Writer One</a><span>Additional unrelated text</span></div>",
      "hidden_headline" => "<h2 hidden><a href='/stories/one'>Independent regional report one</a></h2>#{author}#{date}"
    }
    html = "<html><head><title>Regional reporting</title></head><body><main>" \
           "#{cases.map { |name, content| "<article data-case='#{name}'>#{content}</article>" }.join}</main></body></html>"

    with_url_page("https://publisher.example/", html) do |page|
      before = page.evaluate("document.body.innerHTML")
      page.add_script_tag(content: source)
      results = JSON.parse(page.evaluate("JSON.stringify(window.__socialHeadlineMetadata())")).to_h
      expect(page.evaluate("document.body.innerHTML")).to eq(before)
      expected_author = "[Writer One](https://publisher.example/u/writer)"
      aggregate_failures do
        expect(results.fetch("valid")).to eq([expected_author, "Oct 01, 2026"])
        expect(results.fetch("date_first")).to eq(["Oct 01, 2026", expected_author])
        (cases.keys - %w[valid date_first]).each do |name|
          expect(results.fetch(name)).to be_nil, "#{name}: #{results.fetch(name).inspect}"
        end
      end
    end
  end

  it "retains only proven author metadata during shared cleanup" do
    root = File.expand_path("../../..", __dir__)
    paths = File.readlines(File.join(root, "websieve/manifest.txt"), chomp: true).reject do |line|
      line.empty? || line.start_with?("#")
    end
    source = paths.map { |path| File.read(File.join(root, "websieve", path)) }.join("\n")
    outro = File.read(File.join(root, "websieve/99_outro.js"))
    raise "source-module test boundary changed" unless source.scan(outro).size == 1

    source = source.sub(outro, <<~JS)
      window.__socialMetadataCleanup = function() {
        const root = document.querySelector("main").cloneNode(true);
        stripUIWidgets(root, { preserveCommentCounts: true });
        return root.innerHTML;
      };
      })(window);
    JS
    html = <<~HTML
      <html><body><main><article>
        <h2><a href="/stories/one">Independent regional report one</a></h2>
        <div class="social-author" data-case="valid">
          <a class="social-author__name" href="/u/writer">Writer One</a>
        </div>
        <div class="social-author" data-case="share-owner">
          <a class="social-author__name share-button" href="/share">Share this report</a>
        </div>
        <div class="social-author" data-case="ad-owner">
          <a class="social-author__name ad-overlay" href="/advert">Advert writer</a>
        </div>
        <div class="social-author share-button" data-case="share-parent">
          <a class="social-author__name" href="/u/share">Share writer</a>
        </div>
        <div class="social-date" data-case="date-promotion">
          October 01, 2026 — Get unlimited subscription today
        </div>
        <div class="social-date" data-case="date-valid">Oct 01, 2026</div>
        <div class="social-date" data-case="date-day-first">15 Oct, 2026</div>
        <div class="social-date" data-case="date-day-promotion">
          15 Oct, 2026 — Get unlimited subscription today
        </div>
        <div class="social-date" data-case="date-impossible">32 Oct, 2026</div>
      </article></main></body></html>
    HTML

    with_url_page("https://publisher.example/", html) do |page|
      before = page.evaluate("document.body.innerHTML")
      page.add_script_tag(content: source)
      cleaned = Nokogiri::HTML.fragment(page.evaluate("window.__socialMetadataCleanup()"))
      expect(page.evaluate("document.body.innerHTML")).to eq(before)
      expect(cleaned.at_css("[data-case='valid'] a").text).to eq("Writer One")
      expect(cleaned.at_css("[data-case='share-owner']")).to be_nil
      expect(cleaned.at_css("[data-case='ad-owner']")).to be_nil
      expect(cleaned.at_css("[data-case='share-parent']")).to be_nil
      expect(cleaned.at_css("[data-case='date-promotion']")).to be_nil
      expect(cleaned.at_css("[data-case='date-valid']").text).to eq("Oct 01, 2026")
      expect(cleaned.at_css("[data-case='date-day-first']").text).to eq("15 Oct, 2026")
      expect(cleaned.at_css("[data-case='date-day-promotion']")).to be_nil
      expect(cleaned.at_css("[data-case='date-impossible']")).to be_nil
    end
  end

  it "retains separately supplied author or time when the headline owns only the other field" do
    root = File.expand_path("../../..", __dir__)
    paths = File.readlines(File.join(root, "websieve/manifest.txt"), chomp: true).reject do |line|
      line.empty? || line.start_with?("#")
    end
    source = paths.map { |path| File.read(File.join(root, "websieve", path)) }.join("\n")
    outro = File.read(File.join(root, "websieve/99_outro.js"))
    raise "source-module test boundary changed" unless source.scan(outro).size == 1

    source = source.sub(outro, <<~JS)
      window.__socialHeadlineTime = function() {
        return Array.from(document.querySelectorAll("[data-case]"), function(article) {
          const headline = article.querySelector("h2 a");
          return [article.dataset.case, listMarkdown([{
            card: headline, sourceNode: headline, url: headline.href, text: headline.textContent,
            author: article.dataset.author, time: article.dataset.time
          }])];
        });
      };
      })(window);
    JS
    html = <<~HTML
      <html><body><main><article data-case="author_only" data-time="October 01, 2026">
        <h2><a href="/stories/one">Independent regional report one</a></h2>
        <div class="social-author">
          <a class="social-author__name" href="/u/writer">Writer One</a>
        </div>
      </article><article data-case="date_only" data-author="Fallback Writer">
        <h2><a href="/stories/two">Independent regional report two</a></h2>
        <div class="social-date">October 02, 2026</div>
      </article><article data-case="both" data-author="Writer Three" data-time="October 03, 2026">
        <h2><a href="/stories/three">Independent regional report three</a></h2>
        <div class="social-author">
          <a class="social-author__name" href="/u/writer-three">Writer Three</a>
        </div>
        <div class="social-date">October 03, 2026</div>
      </article></main></body></html>
    HTML

    with_url_page("https://publisher.example/", html) do |page|
      before = page.evaluate("document.body.innerHTML")
      page.add_script_tag(content: source)
      outputs = JSON.parse(page.evaluate("JSON.stringify(window.__socialHeadlineTime())")).to_h
      expect(page.evaluate("document.body.innerHTML")).to eq(before)
      expect(outputs.fetch("author_only")).to include(
        "Independent regional report one", "[Writer One](https://publisher.example/u/writer)", "October 01, 2026"
      )
      expect(outputs.fetch("date_only")).to include(
        "Independent regional report two", "Fallback Writer", "October 02, 2026"
      )
      expect(outputs.fetch("both").scan("Writer Three").length).to eq(1)
      expect(outputs.fetch("both").scan("October 03, 2026").length).to eq(1)
    end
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
