require File.expand_path('lib/kraken-io/version', __dir__)

Gem::Specification.new do |s|
  s.name        = 'kraken-io'
  s.version     = Kraken::VERSION.dup
  s.authors     = ['Kraken.io', 'Przemek Matylla']
  s.email       = ['support@kraken.io']
  s.homepage    = 'https://github.com/kraken-io/kraken-ruby'
  s.summary     = 'Ruby client for the Kraken.io image optimization API'
  s.description = 'Optimize, resize and convert images with the Kraken.io API: ' \
                  'uploads, URLs, image sets, downloads, callbacks and external storage.'
  s.license     = 'MIT'

  s.files         = Dir['lib/**/*.rb'] + %w[README.md CHANGELOG.md LICENSE]
  s.require_paths = ['lib']

  s.required_ruby_version = '>= 2.1'

  s.metadata = {
    'homepage_uri' => s.homepage,
    'changelog_uri' => "#{s.homepage}/blob/master/CHANGELOG.md",
    'bug_tracker_uri' => "#{s.homepage}/issues",
    'documentation_uri' => 'https://kraken.io/docs/getting-started',
    'rubygems_mfa_required' => 'true'
  }
end
