# frozen_string_literal: true

require "spec_helper"
require "support/extractor_integration_helpers"

RSpec.describe FetchUtil::Extractor, "record label ownership" do
  include_context "extractor integration helpers"

  def record_label_probe
    root = File.expand_path("../../..", __dir__)
    paths = File.readlines(File.join(root, "websieve/manifest.txt"), chomp: true).reject do |line|
      line.empty? || line.start_with?("#")
    end
    source = paths.map { |path| File.read(File.join(root, "websieve", path)) }.join("\n")
    outro = File.read(File.join(root, "websieve/99_outro.js"))
    raise "unexpected extractor closure" unless source.scan(outro).length == 1

    source.sub(outro, <<~JS)
      window.__recordLabels = function(represented) {
        var root = document.querySelector("main");
        var items = Array.from(root.querySelectorAll("[data-primary]")).map(function(source) {
          return {
            sourceNode: source, card: source.parentElement, text: source.textContent.trim(),
            url: source.getAttribute("href")
          };
        });
        var owners = represented ? [{node: root, sourceNodes: [root.querySelector(represented)]}] : [];
        return listUnrepresentedRecordLabels({root: root, items: items}, owners).map(function(part) {
          return part.markdown;
        });
      };
      })(window);
    JS
  end

  def record_card(number, label: "Upcoming", media_url: nil, extra: "")
    destination = "/exhibition/#{number}"
    media_url ||= destination
    "<div class='card exhibition'><div class='media'><a href='#{media_url}'><img src='/#{number}.jpg'></a>" \
      "<div class='badge'>#{label}</div><a href='#{destination}'><img src='/arrow.svg'></a>#{extra}</div>" \
      "<div class='card-body'><div class='card-title'><a data-primary href='#{destination}'>" \
      "<h3>Independent exhibition #{number}</h3></a></div><div>Detailed source description #{number}.</div></div></div>"
  end

  it "renders the physical media labels in source order without altering selected records" do
    cards = (1..6).map { |number| record_card(number, label: "Upcoming #{number}") }.join
    html = "<html><head><title>Public exhibition listings</title></head><body>" \
      "<main><h1>Public exhibition listings</h1><section><h2>Exhibitions</h2>#{cards}</section></main></body></html>"

    with_url_page("https://gallery.example/", html) do |page|
      before = page.evaluate("document.body.outerHTML")
      result = described_class.new.extract(page)
      markdown = result.fetch("markdown")
      expect(result.fetch("contentType")).to eq("list")
      (1..6).each do |number|
        label = "Upcoming #{number}"
        title = "Independent exhibition #{number}"
        expect(markdown.scan(label)).to eq([label])
        expect(markdown).to include("[#{title}](https://gallery.example/exhibition/#{number})")
        expect(markdown.index(label)).to be < markdown.index(title)
      end
      expect(page.evaluate("document.body.outerHTML")).to eq(before)
    end
  end

  it "requires one selected heading and matching visible media without accepting controls or hidden labels" do
    closed_label = record_card(5, label: "Closed").sub(
      "<div class='badge'>Closed</div>",
      "<details><summary>More</summary><div class='badge'>Closed</div></details>"
    )
    hidden_image = record_card(8, label: "Hidden image")
                   .sub("<img src='/8.jpg'>", "<img hidden src='/8.jpg'>")
                   .sub("<a href='/exhibition/8'><img src='/arrow.svg'></a>", "")
    cards = [
      record_card(1, label: "Visible"),
      record_card(2, label: "Mismatch", media_url: "/other"),
      record_card(3, label: "Hidden").sub("class='badge'", "class='badge' hidden"),
      record_card(4, label: "Subscribe"),
      closed_label,
      record_card(6, label: "Competing", extra: "<h3><a data-primary href='/other'>Another record</a></h3>"),
      "<nav>#{record_card(7, label: "Navigation")}</nav>",
      hidden_image,
      record_card(9, label: "Unsafe", media_url: "javascript:unsafe()"),
      record_card(10, label: "Interactive").sub("class='badge'", "class='badge' onclick='toggle()'"),
      record_card(11, label: "Interactive parent").sub("class='media'", "class='media' onkeydown='toggle()'"),
      record_card(12, label: "ARIA control").sub("class='badge'", "class='badge' role='checkbox'"),
      record_card(13, label: "Focusable").sub("class='badge'", "class='badge' tabindex='0'"),
      record_card(14, label: "Editable").sub("class='badge'", "class='badge' contenteditable='true'")
    ].join
    with_url_page("https://gallery.example/", "<main>#{cards}</main>") do |page|
      page.add_script_tag(content: record_label_probe)
      before = page.evaluate("document.body.outerHTML")
      expect(page.evaluate("window.__recordLabels()")).to eq(["Visible"])
      expect(page.evaluate("window.__recordLabels('.badge')")).to eq([])
      expect(page.evaluate("document.body.outerHTML")).to eq(before)
    end
  end

  it "escapes Markdown syntax in source-owned labels" do
    with_url_page("https://gallery.example/", "<main>#{record_card(1, label: "*Special*")}</main>") do |page|
      root = File.expand_path("../../..", __dir__)
      page.add_script_tag(content: File.read(File.join(root, "lib/fetch_util/assets/vendor/turndown.js")))
      page.add_script_tag(content: record_label_probe)
      expect(page.evaluate("window.__recordLabels()")).to eq(["\\*Special\\*"])
    end
  end
end
