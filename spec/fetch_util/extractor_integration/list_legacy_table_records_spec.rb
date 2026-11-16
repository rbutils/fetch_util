# frozen_string_literal: true

RSpec.describe "FetchUtil legacy table records" do
  include_context "extractor integration helpers"

  def legacy_record(number, extra: "")
    <<~HTML
      <b>Community update #{number}</b><br>
      <small>October #{number}, 2026 by Writer #{number}</small><br>
      <table><tr><td></td><td>
        <p>Complete report #{number} with <a href="/shared">a shared source</a>
        and <a href="/shared">another shared source</a>.</p>
        <div>Second paragraph #{number} preserves <em>authored emphasis</em> and
        <span class="comments-section">essential comment discussion #{number}</span>.</div>
        #{extra}
      </td></tr></table><br>
    HTML
  end

  def legacy_page(records)
    <<~HTML
      <html><head><title>Community reports</title></head><body>
      <table><tr><td>
        <table><tr><td>#{records}</td><td>
          Resource collection context for readers.
          <a href="/resources/one">First independent resource</a><br>
          <a href="/resources/two">Second independent resource</a><br>
          <a href="/resources/three">Third independent resource</a><br>
          <a href="/resources/four">Fourth independent resource</a><br>
        </td></tr></table>
      </td></tr></table>
      </body></html>
    HTML
  end

  it "retains complete visible records and repeated references in physical order" do
    extra = '<span hidden>Hidden body text</span>' \
            '<details><summary>Public summary</summary><p>Closed body text</p></details>' \
            '<details open><summary>Visible details</summary><p>Open body text</p></details>' \
            '<a href="javascript:alert(1)" onclick="bad()">safe visible label</a>' \
            '<script type="application/json">DO_NOT_RENDER_SCRIPT</script>'
    records = (1..4).map { |number| legacy_record(number, extra: number == 1 ? extra : "") }.join

    with_url_page("https://publisher.example/", legacy_page(records)) do |page|
      before = page.evaluate("document.body.innerHTML")
      payload = extract_payload(page, reader_mode: false)
      markdown = payload.fetch("markdown")

      expect(payload["contentType"]).to eq("list")
      expect(page.evaluate("document.body.innerHTML")).to eq(before)
      expect(markdown.scan("https://publisher.example/shared").length).to eq(8)
      (1..4).each do |number|
        title = markdown.index("Community update #{number}")
        credit = markdown.index("October #{number}, 2026 by Writer #{number}")
        body = markdown.index("Complete report #{number}")
        second = markdown.index("Second paragraph #{number}")
        expect(markdown).to include("essential comment discussion #{number}")
        expect([title, credit, body, second]).not_to include(nil)
        expect([title, credit, body, second]).to eq([title, credit, body, second].sort)
        expect(markdown[title...credit]).to include("\n")
        expect(second).to be < markdown.index("Community update #{number + 1}") if number < 4
      end
      expect(markdown).to include(
        "First independent resource", "Fourth independent resource", "Public summary",
        "Visible details", "Open body text", "safe visible label"
      )
      expect(markdown.scan("Resource collection context for readers.").length).to eq(1)
      %w[one two three four].each do |resource|
        expect(markdown.scan("https://publisher.example/resources/#{resource}").length).to eq(1)
      end
      expect(markdown).not_to include("Hidden body text", "Closed body text", "javascript:", "onclick=", "DO_NOT_RENDER_SCRIPT")
    end
  end

  it "recognizes only complete visible repeated sibling records in layout cells" do
    root = File.expand_path("../../..", __dir__)
    paths = File.readlines(File.join(root, "websieve/manifest.txt"), chomp: true).reject do |line|
      line.empty? || line.start_with?("#")
    end
    source = paths.map { |path| File.read(File.join(root, "websieve", path)) }.join("\n")
    outro = File.read(File.join(root, "websieve/99_outro.js"))
    raise "source-module test boundary changed" unless source.scan(outro).size == 1

    source = source.sub(outro, <<~JS)
      window.__legacyTableRecordCases = function() {
        return Array.from(document.querySelectorAll("[data-case]"), function(cell) {
          return [cell.dataset.case, legacyListTableRecordsInCell(cell).length];
        });
      };
      })(window);
    JS
    valid = legacy_record(1) + legacy_record(2)
    cases = {
      "valid" => valid,
      "singleton" => legacy_record(1),
      "linked_title" => valid.gsub("<b>Community", '<b><a href="/news">Community').gsub("</b>", "</a></b>"),
      "missing_credit" => valid.gsub("<small>", "<span>").gsub("</small>", "</span>"),
      "hidden_record" => legacy_record(1) + legacy_record(2).sub("<b>", "<b hidden>"),
      "intervening_text" => legacy_record(1).sub("<small>", "Foreign material<small>") + legacy_record(2)
    }
    tables = cases.map do |name, content|
      "<table><tr><td data-case='#{name}'>#{content}</td></tr></table>"
    end.join
    tables += "<nav><table><tr><td data-case='navigation'>#{valid}</td></tr></table></nav>"
    tables += "<details><summary>More</summary><table><tr><td data-case='closed'>#{valid}</td></tr></table></details>"
    tables += "<table><tr><th>Data header</th></tr><tr><td data-case='data'>#{valid}</td></tr></table>"

    with_url_page("https://publisher.example/", "<html><body>#{tables}</body></html>") do |page|
      before = page.evaluate("document.body.innerHTML")
      page.add_script_tag(content: source)
      results = page.evaluate("window.__legacyTableRecordCases()").to_h
      expect(results).to eq(cases.keys.to_h { |name| [name, name == "valid" ? 2 : 0] }
                                  .merge("navigation" => 0, "closed" => 0, "data" => 0))
      expect(page.evaluate("document.body.innerHTML")).to eq(before)
    end
  end
end
