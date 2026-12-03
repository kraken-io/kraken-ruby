# Loads KEY=value lines from the .env file in the project root into ENV,
# without overriding variables that are already set.
module DotEnv
  def self.load(path = File.expand_path('../../.env', __dir__))
    return unless File.file?(path)

    File.readlines(path).each do |line|
      line = line.strip
      next if line.empty? || line.start_with?('#')

      key, value = line.sub(/\Aexport\s+/, '').split('=', 2)
      next unless value

      value = value.strip.sub(/\A(['"])(.*)\1\z/, '\2')
      ENV[key.strip] ||= value
    end
  end
end
