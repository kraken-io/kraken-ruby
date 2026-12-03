require 'socket'
require 'securerandom'

# A local HTTP server that behaves like the Kraken.io API, so the
# integration specs exercise Net::HTTP, multipart encoding, timeouts and
# downloads for real, without credentials or network access.
#
# * POST /v1/url and /v1/upload check the credentials and the wait /
#   callback_url rule and answer with a result whose kraked_url points back
#   at this server. A resize Array produces an image set.
# * POST /user_status answers with an account status, or 404 for unknown
#   credentials, like the real API.
# * GET /dl/<id>/<name> serves the "optimized" image: the first half of the
#   original.
# * #enqueue scripts the next answers (status, body, headers, a delay, or a
#   broken connection).
class StubServer
  API_KEY = 'test-key'.freeze
  API_SECRET = 'test-secret'.freeze
  REMOTE_IMAGE = ("\xFF\xD8\xFF\xE0".b + ('remote image bytes ' * 64)).freeze

  Request = Struct.new(:verb, :path, :headers, :body) do
    def json
      JSON.parse(body)
    end

    def form
      MultipartParser.parse(body, headers['content-type'])
    end
  end

  attr_reader :requests, :port

  def initialize
    @requests = []
    @queue = []
    @files = {}
    @lock = Mutex.new
  end

  def start
    @server = TCPServer.new('127.0.0.1', 0)
    @port = @server.addr[1]
    @stopped = false
    @thread = Thread.new { accept_loop }
    self
  end

  def stop
    @stopped = true
    @thread.join
    @server.close
  end

  def url
    "http://127.0.0.1:#{port}"
  end

  def enqueue(options = {})
    @lock.synchronize { @queue << options }
    self
  end

  def last_request
    @lock.synchronize { @requests.last }
  end

  private

  # Closing a socket does not wake up a blocked accept on Ruby 2.1.
  def accept_loop
    until @stopped
      next unless IO.select([@server], nil, nil, 0.02)

      Thread.new(@server.accept) { |client| serve(client) }
    end
  end

  def serve(socket)
    request = read_request(socket)
    @lock.synchronize { @requests << request }
    scripted = @lock.synchronize { @queue.shift }
    if scripted
      sleep scripted[:delay] if scripted[:delay]
      return socket.write(scripted[:raw]) if scripted[:raw]
      return if scripted[:hang_up]

      reply(socket, scripted[:status] || 200, scripted[:body] || {}, scripted[:headers] || {})
    else
      route(socket, request)
    end
  rescue Errno::EPIPE, Errno::ECONNRESET, IOError
    nil
  ensure
    socket.close unless socket.closed?
  end

  def read_request(socket)
    method, path = socket.gets.to_s.split
    headers = {}
    while (line = socket.gets) && line != "\r\n"
      name, value = line.split(':', 2)
      headers[name.downcase] = value.strip
    end
    body = socket.read(headers['content-length'].to_i)
    Request.new(method, path, headers, body.to_s)
  end

  def route(socket, request)
    case [request.verb, request.path]
    when ['POST', '/v1/url'] then optimize(socket, request, request.json)
    when ['POST', '/v1/upload'] then upload(socket, request)
    when ['POST', '/user_status'] then user_status(socket, request.json)
    else
      file = request.verb == 'GET' && @lock.synchronize { @files[request.path] }
      return reply(socket, 200, file, 'Content-Type' => 'image/jpeg') if file

      reply(socket, 404, '<html><body>Not Found</body></html>', 'Content-Type' => 'text/html')
    end
  end

  def upload(socket, request)
    form = request.form
    input = JSON.parse(form['data'].body)
    file = form['file']
    return reply(socket, 400, 'success' => false, 'message' => 'No files found in the request') unless file

    optimize(socket, request, input, file.filename, file.body)
  end

  def optimize(socket, request, input, file_name = nil, content = nil)
    return unless authorized?(socket, input)

    unless input['wait'] || input['callback_url']
      return reply(socket, 422, 'success' => false,
                                'message' => 'You need to specify one of callback_url or wait flags')
    end
    return reply(socket, 200, 'id' => SecureRandom.hex(16)) if input['callback_url']

    file_name ||= File.basename(input['url'].to_s)
    content ||= REMOTE_IMAGE
    if input['resize'].is_a?(Array)
      results = {}
      input['resize'].each { |size| results[size['id']] = result(request, file_name, content) }
      reply(socket, 200, 'success' => true, 'results' => results)
    else
      reply(socket, 200, result(request, file_name, content))
    end
  end

  def result(request, file_name, content)
    optimized = content.byteslice(0, content.bytesize / 2)
    path = "/dl/#{SecureRandom.hex(16)}/#{file_name}"
    @lock.synchronize { @files[path] = optimized }
    {
      'success' => true,
      'file_name' => file_name,
      'original_size' => content.bytesize,
      'kraked_size' => optimized.bytesize,
      'saved_bytes' => content.bytesize - optimized.bytesize,
      'kraked_url' => "http://#{request.headers['host']}#{path}"
    }
  end

  def user_status(socket, input)
    auth = input['auth'] || {}
    unless auth['api_key'] == API_KEY && auth['api_secret'] == API_SECRET
      return reply(socket, 404, 'success' => false, 'error' => 'User not found', 'message' => 'User not found')
    end

    reply(socket, 200, 'success' => true, 'active' => true, 'plan_name' => 'Enterprise',
                       'quota_total' => 1000, 'quota_used' => 400, 'quota_remaining' => 600)
  end

  def authorized?(socket, input)
    auth = input['auth'] || {}
    return true if auth['api_key'] == API_KEY && auth['api_secret'] == API_SECRET

    reply(socket, 401, 'success' => false, 'message' => 'Unknown API Key. Please check your API key and try again.')
    false
  end

  def reply(socket, status, body, headers = {})
    unless body.is_a?(String)
      body = JSON.generate(body)
      headers = { 'Content-Type' => 'application/json' }.merge(headers)
    end
    head = "HTTP/1.1 #{status} Stub\r\nContent-Length: #{body.bytesize}\r\nConnection: close\r\n"
    headers.each { |name, value| head << "#{name}: #{value}\r\n" }
    socket.write(head << "\r\n")
    socket.write(body)
  end
end
