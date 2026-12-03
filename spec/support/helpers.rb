module SpecHelpers
  # Dir.children needs Ruby 2.5.
  def files_in(dir)
    Dir.entries(dir) - %w[. ..]
  end
end

RSpec.configure { |config| config.include SpecHelpers }
