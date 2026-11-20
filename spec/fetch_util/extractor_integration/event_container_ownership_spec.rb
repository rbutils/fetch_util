# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'Event container ownership' do
  include_context 'extractor integration helpers'

  def event_container_probe_source
    root = ENV.fetch('FETCH_UTIL_BOUND_SOURCE_ROOT') { File.expand_path('../../..', __dir__) }
    directory = File.join(root, 'websieve')
    source = File.readlines(File.join(directory, 'manifest.txt'), chomp: true)
                 .reject { |name| name.empty? || name.start_with?('#') }
                 .map { |name| File.read(File.join(directory, name)) }.join("\n")
    raise 'private closure changed' unless source.scan('})(window);').length == 1

    source.sub('})(window);', <<~JS)
      window.eventContainerOwnershipProbe = function() {
        var before = document.body.outerHTML;
        var items = eventCardItems();
        return {
          titles: items.map(function(item) { return item.text; }),
          listing: eventListingPage(),
          sourceUnchanged: before === document.body.outerHTML
        };
      };
      })(window);
    JS
  end

  def dated_article(title, path, date)
    <<~HTML
      <article><h2><a href="#{path}">#{title}</a></h2><time datetime="#{date}">#{date}</time></article>
    HTML
  end

  it 'excludes pointer-event classes while retaining other event substring admissions' do
    html = <<~HTML
      <html><head><title>Community calendar</title></head><body><main>
        <div class="swiper-container-pointer-events">
          #{dated_article("Pointer news", "/stories/pointer", "2026-10-01")}
        </div>
        <div class="swiperPointerEvents">
          #{dated_article("Camel pointer news", "/stories/camel-pointer", "2026-10-01")}
        </div>
        <div class="prevent-updates">
          #{dated_article("Prevent news", "/stories/prevent", "2026-10-02")}
        </div>
        <div class="eventual-results">
          #{dated_article("Eventual news", "/stories/eventual", "2026-10-03")}
        </div>
        <div class="event-list">
          #{dated_article("Event list item", "/program/list", "2026-10-04")}
        </div>
        <div class="eventsGrid">
          #{dated_article("Camel case event", "/program/camel", "2026-10-05")}
        </div>
        <div class="communityevents">
          #{dated_article("Joined event name", "/program/joined", "2026-10-05")}
        </div>
        <div class="swiper-container-pointer-events events">
          #{dated_article("Pointer and events", "/program/both", "2026-10-06")}
        </div>
        <article class="event-card"><h2><a href="/program/card">Explicit event card</a></h2>
          <time datetime="2026-10-07">2026-10-07</time></article>
        #{dated_article("Ticket fallback", "/e/ticket", "2026-10-08")}
      </main></body></html>
    HTML

    with_url_page('https://community.example.test/', html) do |page|
      page.add_script_tag(content: event_container_probe_source)
      result = page.evaluate('eventContainerOwnershipProbe()')

      expect(result.fetch('titles')).to eq(
        [
          'Prevent news', 'Eventual news', 'Event list item', 'Camel case event',
          'Joined event name', 'Pointer and events', 'Explicit event card', 'Ticket fallback'
        ]
      )
      expect(result.fetch('listing')).to eq(true)
      expect(result.fetch('sourceUnchanged')).to eq(true)
    end
  end

  it 'retains all dated news records without classifying pointer-event carousels as events' do
    sections = 3.times.map do |section|
      articles = 4.times.map do |index|
        number = section * 4 + index + 1
        dated_article("Campus story #{number}", "/stories/#{number}", "2026-10-#{format("%02d", number)}")
      end.join
      "<section><h2>News section #{section + 1}</h2><div class=\"swiper-container-pointer-events\">#{articles}</div></section>"
    end.join
    html = "<html><head><title>Example Daily</title></head><body><main><h1>Example Daily</h1>#{sections}</main></body></html>"

    with_url_page('https://news.example.test/', html) do |page|
      page.add_script_tag(content: event_container_probe_source)
      result = page.evaluate('eventContainerOwnershipProbe()')
      before = page.evaluate('document.body.outerHTML')
      payload = FetchUtil::Extractor.new.extract(page)
      markdown = payload.fetch('markdown')
      positions = (1..12).map { |number| markdown.index("Campus story #{number}]") }

      expect(result.fetch('titles')).to eq([])
      expect(result.fetch('listing')).to eq(false)
      expect(result.fetch('sourceUnchanged')).to eq(true)
      expect(payload.fetch('contentType')).to eq('list')
      expect(positions).not_to include(nil)
      expect(positions).to eq(positions.sort)
      expect(page.evaluate('document.body.outerHTML')).to eq(before)
    end
  end
end
