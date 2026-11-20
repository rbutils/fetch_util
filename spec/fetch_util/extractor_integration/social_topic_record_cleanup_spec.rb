# frozen_string_literal: true

require "nokogiri"

RSpec.describe "FetchUtil social topic record cleanup" do
  include_context "extractor integration helpers"

  def social_topic_records
    (1..6).map do |number|
      topic = [2, 5].include?(number) ? "tag-the-social-network" : "tag-filmmaking"
      <<~HTML
        <div class="widget #{topic}" data-record="#{number}" #{"data-owner-check='visible'" if number == 2}>
          <article class="story-card">
            <h2><a href="/stories/report-#{number}">Independent film report number #{number}</a></h2>
            <p>Local reporting explains the evidence for this production.</p>
            <div class="metadata"><a href="/author/writer-#{number}">Writer #{number}</a>
              <time datetime="2026-10-#{10 + number}">October #{10 + number}, 2026</time></div>
          </article>
        </div>
      HTML
    end.join
  end

  def social_topic_page
    <<~HTML
      <html><head><title>Regional reporting</title></head><body><main>
        <h1>Regional reporting</h1>
        #{social_topic_records}
        <div class="social-share" data-control="share"><a href="/share">Share this article</a></div>
        <div class="ad-overlay" data-control="ad">Advertisement offer</div>
        <div class="tag-social-network ad-container" data-control="ad-record"><article>
          <h2><a href="/advertisement">Advertisement report</a></h2><p>Advertised material</p>
        </article></div>
        <div class="tag-social-network social-share" data-control="share-record"><article>
          <h2><a href="/share/report">Share this independent report</a></h2><p>Share this report</p>
        </article></div>
        <div class="tag-social-network ad-overlay" data-control="ad-overlay-record"><article>
          <h2><a href="/promotion/overlay">Promotional overlay article</a></h2><p>Sponsored offer</p>
        </article></div>
        <div class="tag-social-network" data-testid="share-dialog" data-control="share-dialog-record"><article>
          <h2><a href="/promotion/share">Share dialog promotion article</a></h2><p>Share content</p>
        </article></div>
        <div class="tag-social-network" id="ad-overlay-promotion" data-control="id-overlay-record"><article>
          <h2><a href="/promotion/id">Advertising overlay promotion</a></h2><p>Sponsored offer</p>
        </article></div>
        <div class="tag-social-network-share" data-control="topic-share-record"><article>
          <h2><a href="/promotion/topic">Social sharing promotion article</a></h2><p>Share content</p>
        </article></div>
        <div class="tag-social-network AD-OVERLAY" data-control="uppercase-ad" data-owner-check="uppercase-ad"><article>
          <h2><a href="/promotion/uppercase">Mixed case advertising promotion</a></h2><p>Sponsored offer</p>
        </article></div>
        <div class="tag-social-network" data-testid="SHARE-dialog" data-control="uppercase-share"
          data-owner-check="uppercase-share"><article>
          <h2><a href="/promotion/uppercase-share">Mixed case sharing promotion</a></h2><p>Share content</p>
        </article></div>
        <div data-testid="share-dialog">
          <div class="tag-social-network" data-owner-check="nested-share"><article>
            <h2><a href="/promotion/nested">Nested share promotion article</a></h2><p>Share content</p>
          </article></div>
        </div>
        <div class="tag-social-network" hidden data-owner-check="hidden"><article>
          <h2><a href="/stories/hidden-topic">Hidden topic story title</a></h2><p>Hidden notes</p>
        </article></div>
        <article hidden><h2><a href="/stories/hidden">Hidden film report</a></h2>
          <p>Hidden production notes.</p></article>
      </main></body></html>
    HTML
  end

  it "retains all visible records and excludes actual controls in both outputs" do
    with_url_page("https://publisher.example/archive", social_topic_page) do |page|
      before = page.evaluate("document.body.innerHTML")
      payload = extract_payload(page, reader_mode: false)
      expect(page.evaluate("document.body.innerHTML")).to eq(before)
      expect(payload.fetch("contentType")).to eq("list")

      %w[html markdown].each do |format|
        output = payload.fetch(format)
        titles = (1..6).map { |number| "Independent film report number #{number}" }
        titles.each_with_index do |title, index|
          expect(output).to include(title, "https://publisher.example/stories/report-#{index + 1}")
        end
        expect(titles.map { |title| output.index(title) }).to eq(titles.map { |title| output.index(title) }.sort)
        expect(output).not_to include(
          "Share this article", "Advertisement offer", "Hidden film report",
          "Mixed case advertising promotion", "Mixed case sharing promotion",
          "Nested share promotion article", "Hidden topic story title"
        )
      end
    end
  end

  it "does not confuse article topic classes with share or advertisement controls during cleanup" do
    root = File.expand_path("../../..", __dir__)
    paths = File.readlines(File.join(root, "websieve/manifest.txt"), chomp: true).reject do |line|
      line.empty? || line.start_with?("#")
    end
    source = paths.map { |path| File.read(File.join(root, "websieve", path)) }.join("\n")
    outro = File.read(File.join(root, "websieve/99_outro.js"))
    raise "source-module test boundary changed" unless source.scan(outro).size == 1

    source = source.sub(outro, <<~JS)
      window.__socialTopicCleanup = function() {
        var ownership = {};
        document.querySelectorAll("[data-owner-check]").forEach(function(node) {
          ownership[node.dataset.ownerCheck] = socialTopicOwnsArticleRecord(node);
        });
        var clone = document.querySelector("main").cloneNode(true);
        stripUIWidgets(clone, { preserveCommentCounts: true });
        var stripped = clone.innerHTML;
        cleanupListRoot(clone);
        return { stripped: stripped, list: clone.innerHTML, ownership: ownership };
      };
      })(window);
    JS

    with_url_page("https://publisher.example/", social_topic_page) do |page|
      before = page.evaluate("document.body.innerHTML")
      page.add_script_tag(content: source)
      results = page.evaluate("window.__socialTopicCleanup()")
      cleaned = Nokogiri::HTML.fragment(results.fetch("stripped"))
      list_cleaned = Nokogiri::HTML.fragment(results.fetch("list"))
      expect(page.evaluate("document.body.innerHTML")).to eq(before)
      expect(results.fetch("ownership")).to eq(
        "visible" => true, "uppercase-ad" => false, "uppercase-share" => false,
        "nested-share" => false, "hidden" => false
      )
      expect(cleaned.css("[data-record]").map { |node| node["data-record"] }).to eq(%w[1 2 3 4 5 6])
      expect(list_cleaned.css("[data-record]").map { |node| node["data-record"] }).to eq(%w[1 2 3 4 5 6])
      expect(cleaned.at_css("[data-control='share']")).to be_nil
      expect(cleaned.at_css("[data-control='ad']")).to be_nil
      expect(cleaned.at_css("[data-control='ad-record']")).to be_nil
      expect(cleaned.at_css("[data-control='share-record']")).to be_nil
      expect(cleaned.at_css("[data-control='ad-overlay-record']")).to be_nil
      expect(cleaned.at_css("[data-control='share-dialog-record']")).to be_nil
      expect(cleaned.at_css("[data-control='id-overlay-record']")).to be_nil
      expect(cleaned.at_css("[data-control='topic-share-record']")).to be_nil
    end
  end
end
