# frozen_string_literal: true

require 'spec_helper'
require 'support/extractor_integration_helpers'

RSpec.describe 'Repeated SVG chart labels' do
  include_context 'extractor integration helpers'

  def chart_svg(name, values)
    groups = values.map do |label|
      %(<g><rect width="20" height="20"><title>#{label}</title></rect><text aria-hidden="true">visual</text></g>)
    end.join
    %(<svg xmlns="http://www.w3.org/2000/svg" role="img" aria-label="#{name}">#{groups}</svg>)
  end

  it 'preserves named chart values in source order without publishing hidden or decorative marks' do
    chart = chart_svg('Weekday collection', ['Monday: 26%', 'Tuesday: 25%', 'Wednesday: 21%'])
    hidden = chart_svg('Hidden data', ['Private one: 80%', 'Private two: 20%'])
    html = <<~HTML
      <html><head><title>Published collection statistics</title></head><body><main><article>
      <h1>Published collection statistics</h1>
      <p>These statistics describe the collection dates for households in our community.</p>
      <figure>#{chart}<figcaption>Reported collection by weekday.</figcaption></figure>
      <div hidden>#{hidden}</div>
      <p>Additional information explains how the figures were gathered and how they should be interpreted.</p>
      </article></main></body></html>
    HTML
    with_url_page('https://example.test/statistics', html) do |page|
      before = page.evaluate('document.body.innerHTML')
      result = extract(page)
      markdown = result.fetch('markdown')
      labels = ['Weekday collection', 'Monday: 26%', 'Tuesday: 25%', 'Wednesday: 21%']
      expect(labels.map { |label| markdown.index(label) }).to all(be_a(Integer))
      expect(labels.map { |label| markdown.index(label) }).to eq(labels.map { |label| markdown.index(label) }.sort)
      expect(markdown).not_to include('Private one', 'Private two', 'visual')
      expect(page.evaluate('document.body.innerHTML')).to eq(before)
    end
  end

  it 'does not promote ambiguous marks, hidden marks, decorative images or navigation into chart data' do
    ambiguous = chart_svg('Ambiguous chart', ['Visible: 10%', 'Sensitive tooltip'])
    partial = chart_svg('Partial chart', ['Public: 10%', 'Hidden mark: 90%'])
              .sub('<g><rect width="20" height="20"><title>Hidden mark', '<g hidden><rect width="20" height="20"><title>Hidden mark')
    decorative = chart_svg('Decorative chart', ['Decorative one: 10%', 'Decorative two: 90%'])
                 .sub('role="img"', 'role="presentation"')
    navigation = chart_svg('Navigation chart', ['Navigation one: 10%', 'Navigation two: 90%'])
    html = <<~HTML
      <html><head><title>Published report</title></head><body><main><article>
      <h1>Published report</h1><p>Read the full published explanation of this report and its methodology.</p>
      #{ambiguous} #{partial} #{decorative}
      <nav>#{navigation}</nav>
      <p>More independent information explains the findings and the limitations of these measurements.</p>
      </article></main></body></html>
    HTML
    with_url_page('https://example.test/report', html) do |page|
      markdown = extract(page).fetch('markdown')
      expect(markdown).not_to include('Sensitive tooltip', 'Hidden mark: 90%', 'Decorative one: 10%',
                                      'Navigation one: 10%', 'Public: 10%', 'Visible: 10%')
    end
  end
end
