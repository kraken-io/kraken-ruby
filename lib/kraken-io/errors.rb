module Kraken
  # Base class of every error raised by this library.
  #
  # status_code - HTTP status, when the API answered
  # data        - decoded JSON body of the answer, if there was one
  # response    - the Kraken::HTTP::Result, if there was one
  class Error < StandardError
    attr_reader :status_code, :data, :response

    def initialize(message = nil, options = {})
      super(message)
      @status_code = options[:status_code]
      @data = options[:data]
      @response = options[:response]
    end

    # The error in the shape of an API error answer.
    def to_h
      hash = data.is_a?(Hash) ? data.dup : {}
      hash['success'] = false
      hash['message'] = message
      hash['status_code'] = status_code if status_code
      hash
    end
  end

  # The API answered with an error status or "success": false. The
  # subclasses below are raised for the statuses in STATUS_ERRORS, and
  # ServerError for any 5xx.
  class APIError < Error; end

  class BadRequestError < APIError; end
  class AuthenticationError < APIError; end
  class PaymentRequiredError < APIError; end
  class AccountSuspendedError < APIError; end
  class NotFoundError < APIError; end
  class FileTooLargeError < APIError; end
  class UnsupportedMediaTypeError < APIError; end
  class ValidationError < APIError; end
  class RateLimitError < APIError; end
  class ServerError < APIError; end

  # A successful status, but the body is not a JSON object.
  class ResponseError < Error; end

  # The API could not be reached.
  class ConnectionError < Error; end

  # The API did not answer in time.
  class TimeoutError < Error; end

  STATUS_ERRORS = {
    400 => BadRequestError,
    401 => AuthenticationError,
    402 => PaymentRequiredError,
    403 => AccountSuspendedError,
    404 => NotFoundError,
    413 => FileTooLargeError,
    415 => UnsupportedMediaTypeError,
    422 => ValidationError,
    429 => RateLimitError
  }.freeze

  def self.error_class_for(status)
    return STATUS_ERRORS[status] if STATUS_ERRORS.key?(status)
    return ServerError if status.to_i >= 500

    APIError
  end
end
