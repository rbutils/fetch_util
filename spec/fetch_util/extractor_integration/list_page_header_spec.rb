# frozen_string_literal: true

require "spec_helper"
require "support/extractor_integration_helpers"

RSpec.describe "FetchUtil list page heading ownership" do
  include_context "extractor integration helpers"
  include_context "isolated extractor browser"

  def with_heading_probe(html)
    root = File.expand_path("../../..", __dir__)
    paths = File.readlines(File.join(root, "websieve/manifest.txt"), chomp: true).reject do |line|
      line.empty? || line.start_with?("#")
    end
    source = paths.map { |path| File.read(File.join(root, "websieve", path)) }.join("\n")
    source = source.sub(File.read(File.join(root, "websieve/99_outro.js")), <<~JS)
      window.__headingProbe = function() {
        var root = visibleListClone(document.querySelector("main"));
        cleanupListRoot(root);
        return root.innerHTML;
      };
      window.__sectionLinkProbe = function() {
        var root = document.querySelector("main");
        var items = Array.from(root.querySelectorAll("article")).map(function(node) { return {sourceNode: node}; });
        return Array.from(root.querySelectorAll("h2")).map(function(node) {
          return listLinkedSectionHeading(node, root, items, new Set());
        });
      };
      })(window);
    JS
    with_url_page("https://events.example/sessions", "<html><body>#{html}</body></html>") do |page|
      page.add_script_tag(content: source)
      yield page
    end
  end

  it "preserves the main page heading but not header controls without mutating the source" do
    with_heading_probe(<<~HTML) do |page|
      <main><header><nav>Breadcrumb</nav><h1>Public developer events</h1>
      <p>Join the public event and learn about the release.</p>
      <p>Our newsletter investigation explains how copyright affects public archives.</p>
      <p style="display:none">Hidden header paragraph.</p>
      <p><a href="/account">Account control</a></p>
      <p>Join <a href="/guide">the complete public guide</a> for practical details.</p>
      <p>Subscribe to <a href="/newsletter">our newsletter</a> for updates.</p>
      <div><a href="/edit" aria-label="Edit this page">Edit nested page</a></div>
      <a href="/edit">Edit page</a></header><p>Page introduction.</p></main>
    HTML
      before = page.evaluate("document.body.innerHTML")
      result = page.evaluate("window.__headingProbe()")
      expect(result).to include("<h1>Public developer events</h1>", "Page introduction.",
                                "Join the public event and learn about the release.",
                                "Our newsletter investigation explains how copyright affects public archives.",
                                "the complete public guide")
      expect(result).not_to include("Breadcrumb", "Edit page", "Hidden header paragraph", "Account control",
                                    "our newsletter", "Edit nested page")
      expect(page.evaluate("document.body.innerHTML")).to eq(before)
    end
  end

  it "preserves owned header media and structured introduction" do
    with_heading_probe(<<~HTML) do |page|
      <main><header><h1>Public developer events</h1>
      <figure><img src="/hero.jpg" alt="Developers celebrating"><figcaption>Community gathering</figcaption></figure>
      <ul><li>Learn about the release</li><li>Meet the maintainers</li></ul>
      <p><a href="/schedule">Read the complete event schedule and speaker details</a></p>
      <a href="/guide">Explore the complete developer guide</a>
      <p><a href="/account">Understanding your developer account</a></p>
      <p><a href="/edit">Edit this page for your own project tutorial</a></p>
      <a href="/gallery"><img src="/gallery.jpg" alt="Browse the event gallery"></a>
      <figure><figcaption><p>Subscribe</p></figcaption></figure>
      </header><p>Page introduction.</p></main>
    HTML
      result = page.evaluate("window.__headingProbe()")
      expect(result).to include("Developers celebrating", "Community gathering", "Learn about the release",
                                "Meet the maintainers", "Read the complete event schedule and speaker details",
                                "Explore the complete developer guide", "Understanding your developer account",
                                "Edit this page for your own project tutorial", "Browse the event gallery",
                                "<figcaption><p>Subscribe</p></figcaption>")
    end
  end

  it "strips a source-supplied ownership marker outside the proved header" do
    with_heading_probe(<<~HTML) do |page|
      <main><header><h1>Public developer events</h1><p>Owned introduction.</p></header>
      <p data-fetch-util-owned-header-prose>Untrusted outside paragraph.</p></main>
    HTML
      result = page.evaluate("window.__headingProbe()")
      expect(result).to include("Untrusted outside paragraph.")
      expect(result).not_to include('data-fetch-util-owned-header-prose=""' \
                                    '>Untrusted outside paragraph.')
    end
  end

  it "accepts a self-anchor section heading but rejects other same-page navigation" do
    with_heading_probe(<<~HTML) do |page|
      <main><h2 id="resources"><a href="/sessions#resources">Resources</a></h2>
      <h2><a href="/sessions#other">Jump elsewhere</a></h2>
      <article><h3>First record</h3></article><article><h3>Second record</h3></article></main>
    HTML
      expect(page.evaluate("window.__sectionLinkProbe()")).to eq([true, false])
    end
  end

  it "does not preserve ambiguous, hidden, linked, or banner headings" do
    [
      '<header><h1>First heading</h1></header><h1>Second heading</h1>',
      '<header><h1 style="display:none">Hidden heading</h1></header>',
      '<header><a href="/elsewhere"><h1>Linked heading</h1></a></header>',
      '<header><article><h1>Nested record heading</h1></article></header>',
      '<header role="banner"><h1>Banner heading</h1></header>'
    ].each do |header|
      with_heading_probe("<main>#{header}<p>Page introduction.</p></main>") do |page|
        result = page.evaluate("window.__headingProbe()")
        expect(result).not_to include("<header", "Hidden heading", "Linked heading", "Banner heading",
                                      "First heading", "Nested record heading")
        expect(result).to include("Page introduction.")
      end
    end
  end
end
