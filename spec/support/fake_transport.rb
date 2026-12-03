# In-memory stand-in for Kraken::HTTP. Answers are queued with #respond and
# #fail_with; every request is recorded.
class FakeTransport
  Request = Struct.new(:verb, :url, :headers, :body) do
    def json
      JSON.parse(body)
    end

    def form
      MultipartParser.parse(body, headers['Content-Type'])
    end
  end

  attr_accessor :open_timeout, :read_timeout
  attr_reader :requests

  def initialize
    @requests = []
    @queue = []
  end

  def respond(status = 200, body = { 'success' => true }, headers = {}, reason = 'OK')
    body = JSON.generate(body) unless body.is_a?(String)
    @queue << Kraken::HTTP::Result.new(status, reason, headers, body, nil)
    self
  end

  def fail_with(error)
    @queue << error
    self
  end

  # A successful answer whose body arrives in several chunks.
  def respond_in_chunks(chunks)
    @queue << [chunks, nil]
    self
  end

  # Yields the body in chunks, then raises error (a broken download).
  def break_after(chunks, error)
    @queue << [chunks, error]
    self
  end

  def last_request
    requests.last
  end

  def request(method, url, headers = {}, body = nil, &block)
    requests << Request.new(method, url, headers, body)
    answer = @queue.shift || Kraken::HTTP::Result.new(200, 'OK', {}, '{"success":true}', nil)
    raise answer if answer.is_a?(Exception)

    if answer.is_a?(Array)
      chunks, error = answer
      chunks.each(&block)
      raise error if error

      return Kraken::HTTP::Result.new(200, 'OK', {}, nil, nil)
    end

    if block_given? && answer.status >= 200 && answer.status < 300
      yield answer.body
      return Kraken::HTTP::Result.new(answer.status, answer.reason, answer.headers, nil, nil)
    end
    answer
  end
end
