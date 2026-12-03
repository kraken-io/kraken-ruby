require 'json'
require 'uri'

module Kraken
  # Decodes the result Kraken.io POSTs to your callback_url and returns a
  # Kraken::Response.
  #
  # The result is JSON when the request had "json" => true (recommended),
  # and form-encoded otherwise. In form-encoded results "true"/"false" become
  # booleans and whole numbers become Integers.
  #
  #   # Rails
  #   result = Kraken.parse_callback(request.raw_post, request.content_type)
  #
  #   # Rack / Sinatra
  #   result = Kraken.parse_callback(request.body, request.content_type)
  def self.parse_callback(body, content_type = nil)
    body = body.read if body.respond_to?(:read)
    text = body.to_s.dup.force_encoding(Encoding::UTF_8).strip
    raise ArgumentError, 'Callback body is empty' if text.empty?

    if content_type.to_s.downcase.include?('json') || text.start_with?('{')
      data = parse_callback_json(text)
    else
      data = {}
      URI.decode_www_form(text).each { |key, value| data[key] = convert_form_value(value) }
    end
    Response.new(data)
  end

  def self.parse_callback_json(text)
    data = JSON.parse(text)
    raise ArgumentError, 'Callback body is not a JSON object' unless data.is_a?(Hash)

    data
  rescue JSON::ParserError => e
    raise ArgumentError, "Callback body is not valid JSON: #{e.message}"
  end
  private_class_method :parse_callback_json

  def self.convert_form_value(value)
    case value
    when 'true' then true
    when 'false' then false
    when /\A-?\d+\z/ then value.to_i
    else value
    end
  end
  private_class_method :convert_form_value
end
