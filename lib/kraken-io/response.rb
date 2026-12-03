require 'json'

module Kraken
  # A decoded API answer.
  #
  #   response.success      # => true
  #   response.kraked_url   # => "https://dl.kraken.io/..."
  #   response[:kraked_url] # same, string or symbol keys
  #   response.to_h         # => { "success" => true, ... }
  #
  # Any key of the answer can be read as a method. The fields below return
  # nil when the answer does not have them.
  class Response
    FIELDS = %w[
      success id file_name original_size kraked_size saved_bytes
      kraked_url results active plan_name quota_total quota_used quota_remaining
    ].freeze

    # The Kraken::Error behind a failed response, when errors are not raised.
    attr_reader :error

    def initialize(data = {}, http = nil, error = nil)
      if !data.is_a?(Hash) && data.respond_to?(:body)
        http = data
        data = JSON.parse(http.body)
      end
      @data = stringify_keys(data || {})
      @http = http
      @error = error
    end

    def self.from_error(error)
      new(error.to_h, error.response, error)
    end

    FIELDS.each do |field|
      define_method(field) { @data[field] }
    end

    def message
      @data['message'] || @data['error']
    end

    # False only for errors. An answer in callback mode has no "success"
    # key, just an "id", and counts as successful.
    def success?
      @data['success'] != false
    end

    def [](key)
      @data[key.to_s]
    end

    def fetch(key, *default, &block)
      @data.fetch(key.to_s, *default, &block)
    end

    def key?(key)
      @data.key?(key.to_s)
    end
    alias include? key?

    def keys
      @data.keys
    end

    def to_h
      @data.dup
    end
    alias to_hash to_h
    alias parsed_response to_h

    def to_json(*args)
      @data.to_json(*args)
    end

    # HTTP status of the answer, as an Integer.
    def code
      return @http.status if @http

      @data['status_code']
    end
    alias status_code code

    def headers
      @http ? @http.headers : {}
    end

    def body
      @http ? @http.body : JSON.generate(@data)
    end

    # The Net::HTTPResponse, when there was one.
    def original_response
      @http.raw if @http
    end

    def ==(other)
      to_h == (other.is_a?(Response) ? other.to_h : other)
    end

    def inspect
      "#<Kraken::Response #{@data.inspect}>"
    end
    alias to_s inspect

    def respond_to_missing?(name, include_private = false)
      @data.key?(name.to_s) || super
    end

    def method_missing(name, *args, &block)
      key = name.to_s
      return @data[key] if args.empty? && @data.key?(key)

      super
    end

    private

    def stringify_keys(hash)
      result = {}
      hash.each { |key, value| result[key.to_s] = value }
      result
    end
  end
end
