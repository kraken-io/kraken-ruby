require 'securerandom'
require 'uri'

module Kraken
  # Builds a multipart/form-data body.
  class Multipart
    attr_reader :boundary

    def initialize(boundary = "----KrakenRuby#{SecureRandom.hex(12)}")
      @boundary = boundary
      @parts = []
    end

    def add_field(name, value)
      @parts << ["Content-Disposition: form-data; name=\"#{name}\"", value.to_s]
      self
    end

    def add_file(name, filename, content_type, content)
      disposition = "Content-Disposition: form-data; name=\"#{name}\"; #{filename_params(filename)}"
      @parts << ["#{disposition}\r\nContent-Type: #{content_type}", content]
      self
    end

    def content_type
      "multipart/form-data; boundary=#{boundary}"
    end

    def body
      body = ''.b
      @parts.each do |head, content|
        body << "--#{boundary}\r\n#{head}\r\n\r\n".b << content.to_s.b << "\r\n".b
      end
      body << "--#{boundary}--\r\n".b
    end

    private

    # Quotes are escaped the way browsers do it. Names that are not ASCII
    # also get an RFC 5987 "filename*", which the API's form parser prefers.
    def filename_params(filename)
      name = filename.to_s.gsub(/[\r\n]/, '').gsub('"', '%22')
      return "filename=\"#{name}\"" if name.ascii_only?

      encoded = URI.encode_www_form_component(name).gsub('+', '%20')
      "filename=\"#{name}\"; filename*=UTF-8''#{encoded}"
    end
  end
end
