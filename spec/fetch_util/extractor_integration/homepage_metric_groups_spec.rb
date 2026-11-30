# frozen_string_literal: true

require "spec_helper"
require "support/extractor_integration_helpers"

RSpec.describe FetchUtil::Extractor, "homepage metric groups" do
  include_context "extractor integration helpers"

  def metric_group_probe
    root = File.expand_path("../../..", __dir__)
    paths = File.readlines(File.join(root, "websieve/manifest.txt"), chomp: true).reject do |line|
      line.empty? || line.start_with?("#")
    end
    source = paths.map { |path| File.read(File.join(root, "websieve", path)) }.join("\n")
    outro = File.read(File.join(root, "websieve/99_outro.js"))
    raise "unexpected extractor closure" unless source.scan(outro).length == 1

    source.sub(outro, <<~JS)
      window.__metricGroups = function(represented, selected) {
        var root = document.querySelector("main");
        var source = root.querySelector(selected || "[data-primary]");
        var descriptions = represented ? [{node: root.querySelector(represented)}] : [];
        return listHomepageMetricGroupParts({root: root, items: [{sourceNode: source}]}, descriptions).map(function(part) {
          return part.markdown;
        });
      };
      })(window);
    JS
  end

  def metric_group(prefix, count: 4)
    values = ["12+", "12", "9", "Free"]
    entries = (1..count).map do |number|
      value = values[(number - 1) % values.length]
      "<div><div>#{value}</div><div>#{prefix} label #{number}</div></div>"
    end.join
    "<section><div>#{entries}</div></section>"
  end

  def homepage_with_metrics(metrics)
    records = (1..8).map do |number|
      "<article><h2><a href='/episode-#{number}'>Independent episode #{number}</a></h2>" \
        "<p>Detailed public episode description #{number} with source material.</p></article>"
    end.join
    "<html><head><title>Public episodes</title></head><body><main><h1>Public episodes</h1>" \
      "<section><h2>Latest episodes</h2>#{records}</section>#{metrics}</main></body></html>"
  end

  it "retains every source-ordered value and label without changing selected records" do
    html = homepage_with_metrics(metric_group("Visible", count: 12))
    with_url_page("https://podcast.example/", html) do |page|
      before = page.evaluate("document.body.outerHTML")
      payload = described_class.new.extract(page)
      markdown = payload.fetch("markdown")
      expect(payload.fetch("contentType")).to eq("list")
      (1..12).each do |number|
        label = "Visible label #{number}"
        expect(markdown.scan(/#{Regexp.escape(label)}(?!\d)/)).to eq([label])
        expect(markdown.index(label)).to be > markdown.index("Independent episode 8")
        expect(markdown.index(label)).to be < markdown.index("Visible label #{number + 1}") if number < 12
      end
      expect(markdown).to include("12+ — Visible label 1", "Free — Visible label 4")
      expect(page.evaluate("document.body.outerHTML")).to eq(before)
    end
  end

  it "rejects unowned, hidden, interactive, described and selected groups" do
    clean = metric_group("Visible")
    cases = [
      metric_group("Hidden").sub("<section>", "<section hidden>"),
      metric_group("Disclosure").sub("<section>", "<section><details open>").sub("</section>", "</details></section>"),
      metric_group("Control").sub("Control label 1", "<button>Control label 1</button>"),
      metric_group("Interactive").sub("<section>", "<section onclick='toggle()'>"),
      metric_group("ARIA").sub("<section>", "<section role='navigation'>"),
      metric_group("Advertisement").sub("<section>", "<section class='advertisement'>"),
      metric_group("Sponsored").sub("<section>", "<section class='sponsored-module'>"),
      metric_group("Ancestor").sub("<section>", "<section tabindex='0'>"),
      metric_group("Anchor").sub("<div>12+</div>", "<div id='metrics-start'>12+</div>"),
      metric_group("Marked").sub("<section>", "<section data-fetchutil-homepage-information='true'>"),
      metric_group("Mixed").sub("<div>9</div>", "<div>Many</div>").sub("<div>12</div>", "<div>Several</div>"),
      "<div>#{metric_group("Nested")}</div>"
    ].join
    with_url_page("https://podcast.example/", "<main><a data-primary href='/episode'>Episode</a>#{clean}#{cases}</main>") do |page|
      root = File.expand_path("../../..", __dir__)
      page.add_script_tag(content: File.read(File.join(root, "lib/fetch_util/assets/vendor/turndown.js")))
      page.add_script_tag(content: metric_group_probe)
      before = page.evaluate("document.body.outerHTML")
      expect(page.evaluate("window.__metricGroups()")).to eq(
        ["12+ — Visible label 1\n12 — Visible label 2\n9 — Visible label 3\nFree — Visible label 4"]
      )
      expect(page.evaluate("window.__metricGroups('section')")).to eq([])
      expect(page.evaluate("window.__metricGroups(null, 'section div div')")).to eq([])
      expect(page.evaluate("document.body.outerHTML")).to eq(before)
    end
  end

  it "retains separate identical physical metric groups without merging them" do
    html = "<main><a data-primary href='/episode'>Episode</a>#{metric_group("Repeated")}#{metric_group("Repeated")}</main>"
    with_url_page("https://podcast.example/", html) do |page|
      root = File.expand_path("../../..", __dir__)
      page.add_script_tag(content: File.read(File.join(root, "lib/fetch_util/assets/vendor/turndown.js")))
      page.add_script_tag(content: metric_group_probe)
      groups = page.evaluate("window.__metricGroups()")
      expect(groups.length).to eq(2)
      expect(groups.first).to eq(groups.last)
    end
  end

  it "rejects an interactive main owner" do
    html = "<main onclick='toggle()'><a data-primary href='/episode'>Episode</a>#{metric_group("Interactive")}</main>"
    with_url_page("https://podcast.example/", html) do |page|
      page.add_script_tag(content: metric_group_probe)
      expect(page.evaluate("window.__metricGroups()")).to eq([])
    end
  end

  it "does not promote structurally similar groups outside a homepage" do
    html = "<main><a data-primary href='/episode'>Episode</a>#{metric_group("Article")}</main>"
    with_url_page("https://podcast.example/articles", html) do |page|
      page.add_script_tag(content: metric_group_probe)
      expect(page.evaluate("window.__metricGroups()")).to eq([])
    end
  end

  it "preserves a homepage search form's heading and linked metrics without its controls" do
    metrics = (1..4).map do |number|
      "<div><a href='/metric-#{number}'><div>#{number * 100}</div><div>Metric #{number}</div></a></div>"
    end.join
    form = "<form><h1>Public data search</h1><div>#{metrics}</div>" \
           "<input name='query'><button>Search</button><a href='/advanced'>Advanced search</a></form>"
    html = homepage_with_metrics("").sub("<h1>Public episodes</h1>", form)
    with_url_page("https://podcast.example/", html) do |page|
      before = page.evaluate("document.body.outerHTML")
      result = described_class.new.extract(page)
      expect(result.fetch("markdown")).to include("Public data search", "[100 Metric 1](https://podcast.example/metric-1)")
      expect(result.fetch("markdown")).to include("400 Metric 4")
      expect(result.fetch("html")).not_to include("name=\"query\"", "Advanced search")
      expect(page.evaluate("document.body.outerHTML")).to eq(before)
    end
  end

  it "rejects hidden and interactive form metric groups" do
    entries = (1..3).map do |number|
      "<div><a href='/metric-#{number}'><div>#{number * 100}</div><div>Metric #{number}</div></a></div>"
    end.join
    [
      "<form><h1>Data search</h1><div hidden>#{entries}</div></form>",
      "<form><h1>Data search</h1><div onclick='act()'>#{entries}</div></form>",
      "<form><h1>Data search</h1><div>#{entries.sub("Metric 2", "<span hidden>Metric 2</span>")}</div></form>",
      "<nav><form><h1>Data search</h1><div>#{entries}</div></form></nav>"
    ].each do |form|
      html = homepage_with_metrics("").sub("<h1>Public episodes</h1>", form)
      with_url_page("https://podcast.example/", html) do |page|
        result = described_class.new.extract(page)
        expect(result.fetch("markdown")).not_to include("100 Metric 1")
      end
    end
  end
end
