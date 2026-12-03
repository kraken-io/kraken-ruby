if ENV['COVERAGE'] == '1'
  require 'simplecov'
  SimpleCov.start do
    enable_coverage :branch
    # add_filter was renamed to skip in SimpleCov 1.3.
    respond_to?(:skip) ? skip('/spec/') : add_filter('/spec/')
    minimum_coverage line: 100, branch: 100
  end
end

$LOAD_PATH.unshift File.expand_path('../lib', __dir__)
require 'kraken-io'
require 'json'
require 'stringio'
require 'tmpdir'
require 'pathname'

Dir[File.expand_path('support/**/*.rb', __dir__)].sort.each { |file| require file }

FIXTURES = File.expand_path('fixtures', __dir__)
TEST_IMAGE = File.join(FIXTURES, 'test.gif')

RSpec.configure do |config|
  config.expect_with(:rspec) { |c| c.syntax = :expect }
  config.mock_with(:rspec) { |c| c.verify_partial_doubles = true }
  config.disable_monkey_patching!
  config.order = :random
  Kernel.srand config.seed

  config.filter_run_excluding live: true unless ENV['KRAKEN_LIVE'] == '1'

  # Keep the developer's credentials out of the unit tests.
  config.around(:each) do |example|
    if example.metadata[:live]
      example.run
    else
      saved = ENV.to_hash.select { |key, _| key.start_with?('KRAKEN_API') }
      saved.each_key { |key| ENV.delete(key) }
      begin
        example.run
      ensure
        saved.each { |key, value| ENV[key] = value }
      end
    end
  end
end
