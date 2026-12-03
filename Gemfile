source 'https://rubygems.org'

gemspec

gem 'rake'
gem 'rspec', '~> 3.0'

# The specs use Logger, which is no longer a default gem in Ruby 4.0.
gem 'logger' if RUBY_VERSION >= '3.4'

if RUBY_VERSION >= '2.7'
  gem 'rubocop', '~> 1.0', require: false
  gem 'simplecov', require: false
end
