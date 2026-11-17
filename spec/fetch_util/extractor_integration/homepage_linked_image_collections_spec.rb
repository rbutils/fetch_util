# frozen_string_literal: true

require "spec_helper"
require "support/extractor_integration_helpers"

RSpec.describe FetchUtil::Extractor, "homepage linked image collections" do
  include_context "extractor integration helpers"

  def collection_homepage(sidebar)
    sections = %w[Morning Evening].map do |label|
      records = (1..4).map do |number|
        "<article><h3><a href='/#{label.downcase}/#{number}'>#{label} independent report #{number}</a></h3>" \
          "<p>The newsroom explains the public evidence for this report in detail.</p></article>"
      end.join
      "<section><h2>#{label} reports</h2>#{records}</section>"
    end
    "<html><head><title>Public journal</title></head><body><h1>Public journal</h1>" \
      "#{sections.first}#{sidebar}#{sections.last}</body></html>"
  end

  def linked_image_collection(label = "Selected titles", count: 3)
    records = (1..count).map do |number|
      "<div class='row'><div><a href='/books/#{number}'><img src='/covers/#{number}.jpg' " \
        "alt='#{label} book #{number}'></a></div></div>"
    end.join
    "<section><h2>#{label}</h2><div class='collection'>#{records}</div></section>"
  end

  def collection_list_probe
    root = File.expand_path("../../..", __dir__)
    paths = File.readlines(File.join(root, "websieve/manifest.txt"), chomp: true).reject do |line|
      line.empty? || line.start_with?("#")
    end
    source = paths.map { |path| File.read(File.join(root, "websieve", path)) }.join("\n")
    outro = File.read(File.join(root, "websieve/99_outro.js"))
    raise "unexpected extractor closure" unless source.scan(outro).length == 1

    source.sub(outro, <<~JS)
      window.__collectionListProbe = function(withoutCollection) {
        var preserve = preserveHomepageLinkedImageCollections;
        if (withoutCollection) preserveHomepageLinkedImageCollections = function() { return []; };
        try {
          var result = listContent(collectMetadata(), { portalRoot: true });
          return {
            html: result.html,
            markdown: result.markdown,
            describedMarkdown: result.sectionMarkdownWithDescription || "",
            portalEvidence: result.portalRootEvidence || null,
            arbitrationMarkdown: result.listArbitrationMarkdown,
            sectionCount: result.listExtraction.sectionCount,
            score: result.listExtraction.score,
            items: result.listExtraction.items.map(function(item) {
              return { url: item.url, text: item.text, detail: item.detail, image: item.image };
            })
          };
        } finally {
          preserveHomepageLinkedImageCollections = preserve;
        }
      };
      })(window);
    JS
  end

  it "retains every source-owned image link in place without changing selection or other material" do
    sidebar = "<aside role='complementary'><nav><a href='/topics'>Unrelated navigation</a></nav>" \
      "#{linked_image_collection(count: 12)}<div class='advertisement'>Unrelated advertisement</div></aside>"
    with_url_page("https://journal.example/", collection_homepage(sidebar)) do |page|
      before = page.evaluate("document.body.outerHTML")
      page.add_script_tag(content: collection_list_probe)
      baseline = page.evaluate("window.__collectionListProbe(true)")
      current = page.evaluate("window.__collectionListProbe(false)")
      expect(current.fetch("portalEvidence")).not_to be_nil
      %w[portalEvidence arbitrationMarkdown sectionCount score items].each do |field|
        expect(current.fetch(field)).to eq(baseline.fetch(field))
      end
      %w[html describedMarkdown].each do |field|
        original = baseline.fetch(field)
        updated = current.fetch(field)
        prefix = original.chars.zip(updated.chars).take_while { |left, right| left == right }.length
        original_suffix = original[prefix..]
        updated_suffix = updated[prefix..]
        suffix = original_suffix.chars.reverse.zip(updated_suffix.chars.reverse)
                                .take_while { |left, right| left == right }.length
        addition = updated[prefix, updated.length - prefix - suffix]
        expect(addition).to include("Selected titles", "Selected titles book 12")
        expect(updated[0, prefix] + (suffix.zero? ? "" : updated[-suffix, suffix])).to eq(original)
      end
      payload = described_class.new.extract(page)
      expect(page.evaluate("document.body.outerHTML")).to eq(before)
      expect(payload.fetch("contentType")).to eq("list")
      %w[html markdown].each do |field|
        content = payload.fetch(field)
        expect(content).to include("Selected titles")
        expect(content).not_to include("Unrelated navigation", "Unrelated advertisement")
        expect(content.index("Morning independent report 4")).to be < content.index("Selected titles")
        expect(content.index("Selected titles")).to be < content.index("Evening independent report 1")
        (1..12).each do |number|
          expect(content).to include("Selected titles book #{number}", "/books/#{number}", "/covers/#{number}.jpg")
        end
      end
    end
  end

  it "does not deduplicate physical links or expose hidden records" do
    collection = linked_image_collection.sub("/books/2", "/books/1")
                                        .sub("<div class='row'><div><a href='/books/3'", "<div class='row' hidden><div><a href='/books/3'")
    with_url_page("https://journal.example/", collection_homepage("<aside>#{collection}</aside>")) do |page|
      payload = described_class.new.extract(page)
      %w[html markdown].each do |field|
        expect(payload.fetch(field).scan("https://journal.example/books/1").length).to eq(2)
        expect(payload.fetch(field)).to include("Selected titles book 1", "Selected titles book 2")
        expect(payload.fetch(field)).not_to include("Selected titles book 3")
      end
    end
  end

  it "rejects unsafe, interactive, advertising and ambiguous collections" do
    linked_heading = linked_image_collection("Linked heading")
                     .sub("</h2>", "<a href='/heading'><img src='/heading.jpg' alt='Heading'></a></h2>")
    invalid = {
      "Hidden" => "<aside hidden>#{linked_image_collection("Hidden")}</aside>",
      "Closed" => "<details><summary>Closed</summary><aside>#{linked_image_collection("Closed")}</aside></details>",
      "Advertising" => "<aside class='advertisement'>#{linked_image_collection("Advertising")}</aside>",
      "Sponsored" => "<aside>#{linked_image_collection("Sponsored").sub("class='collection'", "class='sponsored'")}</aside>",
      "Navigation" => "<nav><aside>#{linked_image_collection("Navigation")}</aside></nav>",
      "Interactive" => "<aside>#{linked_image_collection("Interactive").sub("<section>", "<section onclick='toggle()'>")}</aside>",
      "Interactive owner" => "<aside onclick='toggle()'>#{linked_image_collection("Interactive owner")}</aside>",
      "Interactive ancestor" => "<div onclick='toggle()'><aside>#{linked_image_collection("Interactive ancestor")}</aside></div>",
      "External" => "<aside>#{linked_image_collection("External").sub("/books/1", "https://advertiser.example/book")}</aside>",
      "Subscribe control" => "<aside>#{linked_image_collection("Subscribe control").sub("alt='Subscribe control book 1'", "alt='Subscribe'")}</aside>",
      "Login destination" => "<aside>#{linked_image_collection("Login destination").sub("/books/1", "/login")}</aside>",
      "Empty alt" => "<aside>#{linked_image_collection("Empty alt").sub("alt='Empty alt book 1'", "alt=''")}</aside>",
      "Linked heading" => "<aside>#{linked_heading}</aside>",
      "Competing prose" => "<aside>#{linked_image_collection("Competing prose").sub("</section>", "<p>Additional authored material.</p></section>")}</aside>",
      "Competing link" => "<aside>#{linked_image_collection("Competing link").sub("</section>", "<a href='/other'>Other</a></section>")}</aside>",
      "Competing collection" => "<aside>#{linked_image_collection("Competing collection")}#{linked_image_collection("Another collection")}</aside>"
    }
    invalid.each do |label, sidebar|
      with_url_page("https://journal.example/", collection_homepage(sidebar)) do |page|
        before = page.evaluate("document.body.outerHTML")
        payload = described_class.new.extract(page)
        expect(page.evaluate("document.body.outerHTML")).to eq(before)
        %w[html markdown].each { |field| expect(payload.fetch(field)).not_to include("#{label} book 2") }
      end
    end
  end

  it "requires a homepage and independently established portal evidence" do
    sidebar = "<aside>#{linked_image_collection("Standalone")}</aside>"
    with_url_page("https://journal.example/reports", collection_homepage(sidebar)) do |page|
      payload = described_class.new.extract(page)
      %w[html markdown].each { |field| expect(payload.fetch(field)).not_to include("Standalone book 1") }
    end
    sparse = "<html><head><title>Journal</title></head><body><h1>Journal</h1>" \
      "<article><h2><a href='/report'>Independent report</a></h2><p>Public evidence.</p></article>#{sidebar}</body></html>"
    with_url_page("https://journal.example/", sparse) do |page|
      page.add_script_tag(content: collection_list_probe)
      baseline = page.evaluate("window.__collectionListProbe(true)")
      current = page.evaluate("window.__collectionListProbe(false)")
      expect(current.fetch("portalEvidence")).to be_nil
      expect(current).to eq(baseline)
      payload = described_class.new.extract(page)
      %w[html markdown].each { |field| expect(payload.fetch(field)).not_to include("Standalone book 1") }
    end
  end
end
