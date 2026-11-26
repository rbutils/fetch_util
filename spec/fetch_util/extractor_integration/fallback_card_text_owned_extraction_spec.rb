# frozen_string_literal: true

RSpec.describe "Fallback card text in owned extraction" do
  include_context "extractor integration helpers"

  def fallback_owned_source(restore_cache:)
    root = File.expand_path("../../..", __dir__)
    paths = File.readlines(File.join(root, "websieve/manifest.txt"), chomp: true)
                .reject { |line| line.empty? || line.start_with?("#") }
    source = paths.map { |path| File.read(File.join(root, "websieve", path)) }.join("\n")
    sentinel = '"fetch-util:standalone-api:v1"'
    raise "unexpected extraction delivery sentinel" unless source.scan(sentinel).length == 1

    if restore_cache
      current = "      coveredRecordTables: allRecordsTableOwned ? dataTables : []\n"
      previous = "      coveredRecordTables: allRecordsTableOwned ? dataTables : [],\n" \
                 "      fallbackCardText: context.fallbackCardText\n"
      raise "unexpected fallback context" unless source.scan(current).length == 1

      source = source.sub(current, previous)
    end
    source.sub(sentinel, "__fetchUtilDeliverExtractApi")
  end

  def fallback_owned_fixture
    cards = (1..8).map do |number|
      "<article><h3><a href='/stories/#{number}'>Independent publication record number #{number}</a></h3>" \
        "<p class='summary'>#{"A substantive, independently reported publication description. " * 8}</p></article>"
    end.join
    "<!doctype html><html><head><title>Quantum Arboretum Sovereignty</title></head><body><main>" \
      "<h1>Quantum Arboretum Sovereignty</h1>" \
      "<p id='trigger'>Independent introduction with a <a href='/intro'>source reference</a> " \
      "and enough clear prose to remain an authored introduction.</p>#{cards}</main></body></html>"
  end

  def fallback_owned_result(source)
    with_url_page("https://publisher.example.test/", fallback_owned_fixture) do |page|
      page.evaluate(<<~JS)
        (() => {
          const original = Document.prototype.importNode;
          window.fallbackOwnedImportCalls = 0;
          Document.prototype.importNode = function(node, deep) {
            if (node && node.nodeType === 1 && node.getAttribute("id") === "trigger" &&
                !node.isConnected && node.ownerDocument !== document && node.ownerDocument.defaultView === null) {
              const root = node.closest("main");
              if (root && root.querySelector("article p.summary")) {
                window.fallbackOwnedImportCalls += 1;
                root.querySelectorAll("article p.summary").forEach(function(summary) {
                  summary.textContent = "Quantum Arboretum Sovereignty revised independent reporting.";
                });
              }
            }
            return original.call(this, node, deep);
          };
        })()
      JS
      before = page.evaluate("document.body.outerHTML")
      extractor = FetchUtil::Extractor.new(reader_mode: true)
      extractor.define_singleton_method(:private_asset_script) { source } if source
      payload = extractor.extract(page)
      {
        payload: payload, before: before, after: page.evaluate("document.body.outerHTML"),
        imports: page.evaluate("window.fallbackOwnedImportCalls")
      }
    end
  end

  it "rechecks descriptions before the later fallback without changing the physical source" do
    current = fallback_owned_result(fallback_owned_source(restore_cache: false))
    previous = fallback_owned_result(fallback_owned_source(restore_cache: true))
    revised = "Quantum Arboretum Sovereignty revised independent reporting."
    stale = "A substantive, independently reported publication description."
    current_markdown = current.fetch(:payload).fetch("markdown")
    previous_markdown = previous.fetch(:payload).fetch("markdown")

    expect(current.fetch(:before)).to eq(previous.fetch(:before))
    [current, previous].each do |result|
      expect(result.fetch(:after)).to eq(result.fetch(:before))
      expect(result.fetch(:imports)).to be > 0
      expect(result.fetch(:payload).fetch("contentType")).to eq("list")
    end
    expect(current_markdown).to include("Independent introduction", "https://publisher.example.test/intro")
    expect(current_markdown.scan(revised).length).to eq(8)
    expect(current_markdown).not_to include(stale)
    expect(previous_markdown).to include(stale)
    expect(current.fetch(:payload).fetch("html")).to eq(previous.fetch(:payload).fetch("html"))
    expect(current.fetch(:payload).fetch("textContent")).not_to include(stale)

    expected_urls = (1..8).map { |number| "https://publisher.example.test/stories/#{number}" }
    expect(current_markdown.scan(%r{https://publisher\.example\.test/stories/\d+})).to eq(expected_urls)
    expect(previous_markdown.scan(%r{https://publisher\.example\.test/stories/\d+})).to eq(expected_urls)
  end

  it "returns the revised records through the compiled extractor" do
    result = fallback_owned_result(nil)
    markdown = result.fetch(:payload).fetch("markdown")
    revised = "Quantum Arboretum Sovereignty revised independent reporting."
    stale = "A substantive, independently reported publication description."
    expected_urls = (1..8).map { |number| "https://publisher.example.test/stories/#{number}" }

    expect(result.fetch(:after)).to eq(result.fetch(:before))
    expect(result.fetch(:imports)).to be > 0
    expect(result.fetch(:payload).fetch("contentType")).to eq("list")
    expect(markdown).to include("Independent introduction", "https://publisher.example.test/intro")
    expect(markdown.scan(revised).length).to eq(8)
    expect(markdown).not_to include(stale)
    expect(markdown.scan(%r{https://publisher\.example\.test/stories/\d+})).to eq(expected_urls)
  end
end
