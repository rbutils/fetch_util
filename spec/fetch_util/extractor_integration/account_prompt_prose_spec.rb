# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'FetchUtil account-prompt Markdown cleanup' do
  include_context 'extractor integration helpers'

  def account_cleanup_probe
    root = File.expand_path('../../../websieve', __dir__)
    source = File.readlines(File.join(root, 'manifest.txt'), chomp: true)
                 .reject { |line| line.empty? || line.start_with?('#') }
                 .map { |file| File.read(File.join(root, file)) }.join("\n")
    source.sub('})(window);', 'window.accountCleanupProbe = cleanupMarkdownNoise; })(window);')
  end

  def with_account_cleanup
    with_url_page('https://accounts.example.test/reference', '<html><body></body></html>') do |page|
      page.add_script_tag(content: account_cleanup_probe)
      yield ->(text) { page.evaluate_func('(text) => window.accountCleanupProbe(text)', text) }
    end
  end

  it 'keeps complete authored account-related paragraphs, including repeated and formatted content' do
    paragraphs = [
      'Log in and register users with SAML via your existing SSO identity provider, like Google Workspace.',
      'Log in to manage federation policies and keep the published audit trail for each workspace.',
      'Sign in to configure the identity provider and verify its complete security settings.',
      'Create an account with an independent identifier for each service in the documentation.',
      'Create account records with stable identifiers that preserve each published mapping.',
      'Sign in to save time when configuring the identity provider.'
    ]
    rich = 'Log in with **SAML** via [the identity guide](https://accounts.example.test/guide).'
    expected = (['# Published identity reference'] + paragraphs + [rich, paragraphs.first]).join("\n\n")

    with_account_cleanup do |cleanup|
      expect(cleanup.call(expected)).to eq(expected)
    end
  end

  it 'continues removing standalone account controls and specific reading or saved-content prompts' do
    controls = [
      'Log in', 'LOG IN.', 'Sign in', 'Create account', 'Create an account',
      'Sign in to save', 'Sign in to save this article.', 'Log in to continue',
      'Log in to continue reading.', 'Create an account to continue reading',
      'Subscribe to read this story', 'Inloggen', 'Cadastre-se', 'Registra\'t'
    ]
    with_account_cleanup do |cleanup|
      controls.each { |control| expect(cleanup.call(control)).to eq(''), control }
    end
  end

  it 'keeps literal account-like lines inside fenced programs' do
    program = "```text\nLog in\nSign in to save this article.\nCreate an account\n```"
    with_account_cleanup do |cleanup|
      expect(cleanup.call(program)).to eq(program)
    end
  end

  it 'retains a complete identity feature card in the public extraction' do
    description = 'Log in and register users with SAML via your existing SSO identity provider, like Google Workspace.'
    features = (1..8).map do |number|
      "<section><h2>Public capability #{number}</h2><p>Capability #{number} explains how teams " \
        'manage their published projects and preserve the complete supporting information.</p></section>'
    end.join
    html = <<~HTML
      <html><head><title>Workspace capabilities</title></head><body>
        <main><h1>Workspace capabilities</h1>
          <p>This public overview describes the features available to administrators and their teams.</p>
          #{features}
          <section><h2>Identity features</h2><div class="card"><div class="card-body">
            <h3><a href="/documentation/saml">SAML</a></h3><p>#{description}</p>
          </div></div></section>
          <section><h2>Further resources</h2><p>Read the complete documentation and review the available options.</p></section>
        </main>
        <nav><a href="/login">Log in</a></nav>
      </body></html>
    HTML

    with_url_page('https://accounts.example.test/', html) do |page|
      payload = FetchUtil::Extractor.new.extract(page)
      expect(payload.fetch('html')).to include(description)
      expect(payload.fetch('markdown')).to include(description, 'https://accounts.example.test/documentation/saml')
      expect(payload.fetch('markdown')).not_to include('https://accounts.example.test/login')
    end
  end
end
