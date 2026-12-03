require 'net/http'
require 'openssl'
require 'uri'

module Kraken
  # A thin layer over Net::HTTP that turns network failures into
  # Kraken::ConnectionError and Kraken::TimeoutError.
  class HTTP
    Result = Struct.new(:status, :reason, :headers, :body, :raw)

    # Raised when connecting timed out. Nothing reached the API yet, so the
    # request is safe to send again.
    class ConnectTimeout < Kraken::TimeoutError; end

    # Not an IOError on purpose: Net::HTTP would quietly send a GET again.
    class BrokenBody < StandardError; end

    CONNECTION_ERRORS = [
      SocketError, EOFError, OpenSSL::SSL::SSLError, Net::HTTPBadResponse,
      Errno::ECONNREFUSED, Errno::ECONNRESET, Errno::ECONNABORTED, Errno::EHOSTUNREACH,
      Errno::ENETUNREACH, Errno::EPIPE, Errno::ETIMEDOUT, Errno::EADDRNOTAVAIL
    ].freeze

    # Net::WriteTimeout is new in Ruby 2.6.
    READ_TIMEOUTS = %w[ReadTimeout WriteTimeout].select { |name| Net.const_defined?(name) }.map do |name|
      Net.const_get(name)
    end.freeze

    attr_accessor :open_timeout, :read_timeout, :proxy

    def initialize(options = {})
      @open_timeout = options[:open_timeout]
      @read_timeout = options[:read_timeout]
      @proxy = options[:proxy]
    end

    # Sends a request and returns a Result. With a block, the body of a 2xx
    # answer is yielded in chunks instead of being kept in Result#body.
    def request(method, url, headers = {}, body = nil, &block)
      uri = URI.parse(url)
      request = Net::HTTP.const_get(method.to_s.capitalize).new(uri.request_uri, headers)
      request.body = body if body

      reading = false
      connection(uri).start do |http|
        http.request(request) do |response|
          # Net::HTTP sends a GET again when the connection breaks. Once part
          # of the body went to the block, that would duplicate it.
          raise BrokenBody, 'connection broke while reading the answer' if reading

          reading = true
          return read(response, &block)
        end
      end
    rescue Net::OpenTimeout => e
      raise ConnectTimeout, "Timed out connecting to #{uri.host}: #{e.message}"
    rescue *READ_TIMEOUTS => e
      raise Kraken::TimeoutError, "Timed out waiting for #{uri.host}: #{e.message}"
    rescue BrokenBody, *CONNECTION_ERRORS => e
      raise Kraken::ConnectionError, "Could not connect to #{uri.host}: #{e.message} (#{e.class})"
    end

    private

    def connection(uri)
      configure(Net::HTTP.new(uri.host, uri.port, *proxy_args), uri)
    end

    def configure(http, uri)
      http.use_ssl = uri.scheme == 'https'
      http.verify_mode = OpenSSL::SSL::VERIFY_PEER
      http.open_timeout = open_timeout
      http.read_timeout = read_timeout
      # Ruby 2.6+ only.
      http.write_timeout = read_timeout if http.respond_to?(:write_timeout=)
      http
    end

    def proxy_args
      return [:ENV] unless proxy

      uri = proxy.is_a?(URI::Generic) ? proxy : URI.parse(proxy.to_s)
      [uri.host, uri.port, unescape(uri.user), unescape(uri.password)]
    end

    def unescape(value)
      value && URI.decode_www_form_component(value)
    end

    def read(response)
      status = response.code.to_i
      headers = {}
      response.each_header { |name, value| headers[name] = value }

      received = 0
      if block_given? && status >= 200 && status < 300
        response.read_body do |chunk|
          received += chunk.bytesize
          yield chunk
        end
        body = nil
      else
        body = response.body
        received = body.to_s.bytesize
      end
      check_length(headers, received)
      Result.new(status, response.message, headers, body, response)
    end

    # Net::HTTP silently accepts a body that is shorter than its
    # Content-Length, which would save a truncated image. A compressed body
    # is decoded on the fly, so its length cannot be compared.
    def check_length(headers, received)
      expected = headers['content-length']
      return if expected.nil? || headers['content-encoding'] || received >= expected.to_i

      raise BrokenBody, "connection closed after #{received} of #{expected} bytes"
    end
  end
end
