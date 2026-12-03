require 'rspec/core/rake_task'

RSpec::Core::RakeTask.new(:spec)

desc 'Run the specs with 100% line and branch coverage required'
task :coverage do
  ENV['COVERAGE'] = '1'
  Rake::Task[:spec].invoke
end

desc 'Run the specs against the real API (sandbox mode, needs .env)'
task :live do
  ENV['KRAKEN_LIVE'] = '1'
  Rake::Task[:spec].invoke
end

begin
  require 'rubocop/rake_task'
  RuboCop::RakeTask.new(:lint)
rescue LoadError
  desc 'Lint (needs RuboCop, Ruby 2.7+)'
  task(:lint) { abort 'RuboCop is not installed' }
end

task default: :spec
