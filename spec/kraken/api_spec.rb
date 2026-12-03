require 'spec_helper'
require 'logger'

RSpec.describe Kraken::API do
  let(:transport) { FakeTransport.new }
  let(:options) { {} }
  let(:kraken) { described_class.new('key', 'secret', { transport: transport }.merge(options)) }
  let(:result) do
    {
      'success' => true,
      'file_name' => 'header.jpg',
      'original_size' => 324_520,
      'kraked_size' => 165_358,
      'saved_bytes' => 159_162,
      'kraked_url' => 'https://dl.kraken.io/ecdfa5c55d5668b1b5fe9e420554c4ee/header.jpg'
    }
  end

  def sent
    transport.last_request.json
  end

  describe '.new' do
    it 'takes the credentials as arguments' do
      api = described_class.new('k', 's')
      expect([api.api_key, api.api_secret]).to eq %w[k s]
    end

    it 'takes the credentials as options, with symbol or string keys' do
      expect(described_class.new(api_key: 'k', api_secret: 's').api_secret).to eq 's'
      expect(described_class.new('api_key' => 'k', 'api_secret' => 's').api_key).to eq 'k'
    end

    it 'reads the credentials from the environment' do
      ENV['KRAKEN_API_KEY'] = 'env-key'
      ENV['KRAKEN_API_SECRET'] = 'env-secret'
      api = described_class.new
      expect([api.api_key, api.api_secret]).to eq %w[env-key env-secret]
    end

    it 'raises KeyError without a key or secret' do
      expect { described_class.new(api_secret: 's') }.to raise_error(KeyError, /API key.*KRAKEN_API_KEY/)
      expect { described_class.new(api_key: 'k') }.to raise_error(KeyError, /API secret.*KRAKEN_API_SECRET/)
      expect { described_class.new('', 's') }.to raise_error(KeyError)
    end

    it 'rejects extra arguments and unknown options' do
      expect { described_class.new('k', 's', 'x') }.to raise_error(ArgumentError, /wrong number/)
      expect { described_class.new('k', 's', timout: 5) }.to raise_error(ArgumentError, /unknown option\(s\): timout/)
    end

    it 'rejects a negative max_retries' do
      expect { described_class.new('k', 's', max_retries: -1) }.to raise_error(ArgumentError, /max_retries/)
    end

    it 'uses sensible defaults' do
      api = described_class.new('k', 's')
      expect(api.transport).to be_a Kraken::HTTP
      expect(api.transport.open_timeout).to eq 10
      expect(api.transport.read_timeout).to eq 300
      expect(api.base_url).to eq 'https://api.kraken.io'
      expect(api.max_retries).to eq 0
      expect(api.raise_errors).to be false
      expect(api.sandbox).to be false
      expect(api.async?).to be false
      expect(api.user_agent).to eq "kraken-ruby/#{Kraken::VERSION} (Ruby/#{RUBY_VERSION}; " \
                                   '+https://github.com/kraken-io/kraken-ruby)'
    end

    it 'configures timeouts and the proxy' do
      api = described_class.new('k', 's', timeout: 5)
      expect([api.transport.open_timeout, api.transport.read_timeout]).to eq [5, 5]

      api = described_class.new('k', 's', open_timeout: 1, read_timeout: 2, proxy: 'http://proxy:3128')
      expect([api.transport.open_timeout, api.transport.read_timeout]).to eq [1, 2]
      expect(api.transport.proxy).to eq 'http://proxy:3128'
    end

    it 'changes timeouts later' do
      api = described_class.new('k', 's')
      api.timeout = 60
      expect([api.transport.open_timeout, api.transport.read_timeout]).to eq [60, 60]
      api.open_timeout = 3
      api.read_timeout = nil
      expect([api.transport.open_timeout, api.transport.read_timeout]).to eq [3, nil]
    end

    it 'strips the trailing slash of base_url' do
      expect(described_class.new('k', 's', base_url: 'http://localhost:3000/').base_url).to eq 'http://localhost:3000'
    end

    it 'does not show the secret in #inspect' do
      expect(described_class.new('abcdefgh', 'top-secret').inspect).not_to include('top-secret', 'abcdefgh')
    end
  end

  describe '#url' do
    it 'posts the options as JSON and waits for the result' do
      transport.respond(200, result)
      response = kraken.url('https://example.com/header.jpg', lossy: true)

      request = transport.last_request
      expect(request.verb).to eq :post
      expect(request.url).to eq 'https://api.kraken.io/v1/url'
      expect(request.headers).to include('Content-Type' => 'application/json', 'Accept' => 'application/json',
                                         'User-Agent' => kraken.user_agent)
      expect(sent).to eq(
        'lossy' => true, 'wait' => true, 'url' => 'https://example.com/header.jpg',
        'auth' => { 'api_key' => 'key', 'api_secret' => 'secret' }
      )
      expect(response).to be_a Kraken::Response
      expect(response.kraked_url).to eq result['kraked_url']
      expect(response.code).to eq 200
    end

    it 'merges string and symbol keys' do
      kraken.url('https://example.com/a.jpg', 'lossy' => true, :resize => { width: 100 })
      expect(sent).to include('lossy' => true, 'resize' => { 'width' => 100 })
    end

    it 'keeps an explicit wait' do
      kraken.url('https://example.com/a.jpg', wait: false)
      expect(sent['wait']).to be false
    end

    it 'does not wait when a callback_url is given' do
      kraken.url('https://example.com/a.jpg', callback_url: 'https://my.site/cb')
      expect(sent).to include('callback_url' => 'https://my.site/cb')
      expect(sent).not_to have_key('wait')
    end

    it 'uses the callback_url set on the client' do
      kraken.callback_url('https://my.site/default')
      kraken.url('https://example.com/a.jpg')
      expect(sent).to include('callback_url' => 'https://my.site/default')

      kraken.url('https://example.com/a.jpg', 'callback_url' => 'https://my.site/other')
      expect(sent['callback_url']).to eq 'https://my.site/other'

      kraken.url('https://example.com/a.jpg', callback_url: nil)
      expect(sent['callback_url']).to eq 'https://my.site/default'
    end

    it 'waits when callback_url is nil' do
      kraken.url('https://example.com/a.jpg', callback_url: nil)
      expect(sent).to include('wait' => true)
      expect(sent).not_to have_key('callback_url')
    end

    context 'in sandbox mode' do
      let(:options) { { sandbox: true } }

      it 'sends dev, unless the request sets it' do
        kraken.url('https://example.com/a.jpg')
        expect(sent['dev']).to be true
        kraken.url('https://example.com/a.jpg', dev: false)
        expect(sent['dev']).to be false
      end
    end

    it 'accepts nil params' do
      kraken.url('https://example.com/a.jpg', nil)
      expect(sent['wait']).to be true
    end

    it 'checks its arguments' do
      expect { kraken.url(nil) }.to raise_error(ArgumentError, /URL of the image/)
      expect { kraken.url('') }.to raise_error(ArgumentError)
      expect { kraken.url('https://example.com/a.jpg', [:lossy]) }.to raise_error(TypeError, /Hash, got Array/)
      expect(transport.requests).to be_empty
    end

    it 'yields the response and returns the value of the block' do
      transport.respond(200, result)
      value = kraken.url('https://example.com/a.jpg') { |response| response.file_name.upcase }
      expect(value).to eq 'HEADER.JPG'
    end

    it 'talks to base_url' do
      api = described_class.new('k', 's', transport: transport, base_url: 'http://localhost:9000/')
      api.url('https://example.com/a.jpg')
      expect(transport.last_request.url).to eq 'http://localhost:9000/v1/url'
    end
  end

  describe '#upload' do
    def form
      transport.last_request.form
    end

    it 'sends the options and the file as multipart form data' do
      transport.respond(200, result)
      response = kraken.upload(TEST_IMAGE, lossy: true)

      request = transport.last_request
      expect(request.url).to eq 'https://api.kraken.io/v1/upload'
      expect(request.headers['Content-Type']).to start_with 'multipart/form-data; boundary='
      expect(request.headers['User-Agent']).to eq kraken.user_agent
      expect(JSON.parse(form['data'].body)).to eq(
        'lossy' => true, 'wait' => true, 'auth' => { 'api_key' => 'key', 'api_secret' => 'secret' }
      )
      expect(form['file'].filename).to eq 'test.gif'
      expect(form['file'].content_type).to eq 'image/gif'
      expect(form['file'].body).to eq File.binread(TEST_IMAGE)
      expect(response.saved_bytes).to eq 159_162
    end

    it 'takes a Pathname' do
      kraken.upload(Pathname.new(TEST_IMAGE))
      expect(form['file'].filename).to eq 'test.gif'
    end

    it 'takes an open file and does not close it' do
      File.open(TEST_IMAGE, 'rb') do |file|
        kraken.upload(file)
        expect(file).not_to be_closed
      end
      expect(form['file'].filename).to eq 'test.gif'
      expect(form['file'].body).to eq File.binread(TEST_IMAGE)
    end

    it 'takes an IO with a file name' do
      kraken.upload(StringIO.new('png bytes'), { lossy: true }, 'logo.png')
      expect(form['file'].filename).to eq 'logo.png'
      expect(form['file'].content_type).to eq 'image/png'
      expect(form['file'].body).to eq 'png bytes'
    end

    it 'yields the response' do
      transport.respond(200, result)
      expect { |block| kraken.upload(TEST_IMAGE, &block) }.to yield_with_args(Kraken::Response)
    end

    it 'raises for files it cannot read' do
      expect { kraken.upload('/no/such/file.jpg') }.to raise_error(Errno::ENOENT)
      expect { kraken.upload(nil) }.to raise_error(TypeError)
      expect(transport.requests).to be_empty
    end
  end

  describe '#user_status' do
    it 'posts the credentials only' do
      transport.respond(200, 'success' => true, 'active' => true, 'quota_remaining' => 600)
      status = kraken.user_status
      expect(transport.last_request.url).to eq 'https://api.kraken.io/user_status'
      expect(sent).to eq('auth' => { 'api_key' => 'key', 'api_secret' => 'secret' })
      expect(status.quota_remaining).to eq 600
    end

    it 'reports the 404 of unknown credentials as an authentication error' do
      transport.respond(404, 'success' => false, 'message' => 'User not found')
      status = kraken.user_status
      expect(status.error).to be_a Kraken::AuthenticationError
      expect([status.message, status.code]).to eq ['User not found', 404]
    end

    it 'ignores sandbox mode and yields to a block' do
      api = described_class.new('k', 's', transport: transport, sandbox: true)
      expect { |block| api.user_status(&block) }.to yield_with_args(Kraken::Response)
      expect(sent).not_to have_key('dev')
    end
  end

  describe 'errors' do
    {
      400 => Kraken::BadRequestError,
      401 => Kraken::AuthenticationError,
      402 => Kraken::PaymentRequiredError,
      403 => Kraken::AccountSuspendedError,
      404 => Kraken::NotFoundError,
      413 => Kraken::FileTooLargeError,
      415 => Kraken::UnsupportedMediaTypeError,
      422 => Kraken::ValidationError,
      429 => Kraken::RateLimitError,
      500 => Kraken::ServerError,
      503 => Kraken::ServerError,
      418 => Kraken::APIError
    }.each do |status, error_class|
      it "raises #{error_class} for HTTP #{status} with raise_errors" do
        api = described_class.new('k', 's', transport: transport, raise_errors: true)
        transport.respond(status, 'success' => false, 'message' => 'Nope')
        expect { api.url('https://example.com/a.jpg') }.to raise_error(error_class, 'Nope') { |error|
          expect(error.status_code).to eq status
          expect(error.data).to eq('success' => false, 'message' => 'Nope')
          expect(error.response.status).to eq status
        }
      end
    end

    it 'returns a failed response by default' do
      transport.respond(401, 'success' => false, 'message' => 'Unknown API Key')
      response = kraken.url('https://example.com/a.jpg')
      expect(response.success?).to be false
      expect(response.success).to be false
      expect(response.message).to eq 'Unknown API Key'
      expect(response.code).to eq 401
      expect(response.error).to be_a Kraken::AuthenticationError
    end

    it 'passes failed responses to the block' do
      transport.respond(422, 'success' => false, 'message' => 'Bad option')
      expect { |block| kraken.url('https://example.com/a.jpg', &block) }.to yield_with_args(
        having_attributes(success?: false, message: 'Bad option')
      )
    end

    it 'treats "success": false as an error even with HTTP 200' do
      transport.respond(200, 'success' => false, 'message' => 'Something failed')
      response = kraken.url('https://example.com/a.jpg')
      expect(response.error).to be_a Kraken::APIError
      expect(response.message).to eq 'Something failed'
    end

    it 'reads the message from an "error" key' do
      transport.respond(500, 'error' => 'Internal error')
      expect(kraken.url('https://example.com/a.jpg').message).to eq 'Internal error'
    end

    it 'describes error pages' do
      transport.respond(502, "<html>\n <h1>502 Bad Gateway</h1>\n</html>", {}, 'Bad Gateway')
      response = kraken.url('https://example.com/a.jpg')
      expect(response.error).to be_a Kraken::ServerError
      expect(response.message).to eq 'Kraken.io API error (HTTP 502): <html> <h1>502 Bad Gateway</h1> </html>'
    end

    it 'falls back to the status line' do
      transport.respond(500, {}, {}, 'Internal Server Error')
      expect(kraken.url('https://example.com/a.jpg').message).to eq(
        'Kraken.io API error (HTTP 500 Internal Server Error)'
      )
      transport.respond(503, '', {}, nil)
      expect(kraken.url('https://example.com/a.jpg').message).to eq 'Kraken.io API error (HTTP 503)'
    end

    it 'raises ResponseError for a successful answer that is not a JSON object' do
      api = described_class.new('k', 's', transport: transport, raise_errors: true)
      transport.respond(200, 'Service temporarily unavailable')
      expect { api.url('https://example.com/a.jpg') }.to raise_error(
        Kraken::ResponseError, 'Unexpected response from Kraken.io API (HTTP 200): Service temporarily unavailable'
      )
      transport.respond(200, '[1]')
      expect { api.url('https://example.com/a.jpg') }.to raise_error(Kraken::ResponseError)
      transport.respond(200, '')
      expect { api.url('https://example.com/a.jpg') }.to raise_error(Kraken::ResponseError, /\(empty body\)/)
    end

    it 'cuts long bodies and invalid bytes in messages' do
      transport.respond(500, "\xFF#{'x' * 500}")
      message = kraken.url('https://example.com/a.jpg').message
      expect(message).to eq "Kraken.io API error (HTTP 500): �#{'x' * 199}"
    end

    it 'returns network errors as failed responses' do
      transport.fail_with(Kraken::ConnectionError.new('Could not connect'))
      response = kraken.url('https://example.com/a.jpg')
      expect(response.success?).to be false
      expect(response.message).to eq 'Could not connect'
      expect(response.code).to be_nil
    end

    it 'raises network errors with raise_errors' do
      kraken.raise_errors = true
      transport.fail_with(Kraken::TimeoutError.new('Timed out'))
      expect { kraken.url('https://example.com/a.jpg') }.to raise_error(Kraken::TimeoutError)
    end

    it 'logs API errors' do
      output = StringIO.new
      kraken.logger = Logger.new(output)
      transport.respond(422, 'success' => false, 'message' => 'Bad option')
      kraken.url('https://example.com/a.jpg')
      expect(output.string).to include('Kraken.io API error: HTTP 422: Bad option')
    end
  end

  describe 'retries' do
    let(:options) { { max_retries: 2, raise_errors: true } }

    before { allow(Kernel).to receive(:sleep) }

    it 'retries HTTP 429 and 5xx with an exponential backoff' do
      transport.respond(503, '').respond(502, '').respond(200, result)
      expect(kraken.url('https://example.com/a.jpg').kraked_url).to eq result['kraked_url']
      expect(transport.requests.size).to eq 3
      expect(Kernel).to have_received(:sleep).with(1.0).ordered
      expect(Kernel).to have_received(:sleep).with(2.0).ordered
    end

    it 'follows Retry-After' do
      transport.respond(429, {}, 'retry-after' => '7').respond(200, result)
      kraken.url('https://example.com/a.jpg')
      expect(Kernel).to have_received(:sleep).with(7.0)
    end

    it 'ignores a Retry-After that is not a number of seconds' do
      transport.respond(429, {}, 'retry-after' => 'Wed, 21 Oct 2026 07:28:00 GMT')
               .respond(429, {}, 'retry-after' => '-1')
               .respond(200, result)
      kraken.url('https://example.com/a.jpg')
      expect(Kernel).to have_received(:sleep).with(1.0).ordered
      expect(Kernel).to have_received(:sleep).with(2.0).ordered
    end

    it 'gives up after max_retries' do
      3.times { transport.respond(500, 'success' => false, 'message' => 'Down') }
      expect { kraken.url('https://example.com/a.jpg') }.to raise_error(Kraken::ServerError, 'Down')
      expect(transport.requests.size).to eq 3
    end

    it 'does not retry other errors' do
      transport.respond(422, 'success' => false, 'message' => 'Bad option')
      expect { kraken.url('https://example.com/a.jpg') }.to raise_error(Kraken::ValidationError)
      expect(transport.requests.size).to eq 1
    end

    it 'retries failed connections and connect timeouts' do
      transport.fail_with(Kraken::ConnectionError.new('refused'))
               .fail_with(Kraken::HTTP::ConnectTimeout.new('connect timeout'))
               .respond(200, result)
      expect(kraken.upload(TEST_IMAGE).success?).to be true
      expect(transport.requests.map { |r| r.form['file'].body }.uniq).to eq [File.binread(TEST_IMAGE)]
    end

    it 'raises the connection error after the last retry' do
      3.times { transport.fail_with(Kraken::ConnectionError.new('refused')) }
      expect { kraken.url('https://example.com/a.jpg') }.to raise_error(Kraken::ConnectionError)
    end

    it 'never retries read timeouts' do
      transport.fail_with(Kraken::TimeoutError.new('read timeout'))
      expect { kraken.url('https://example.com/a.jpg') }.to raise_error(Kraken::TimeoutError)
      expect(transport.requests.size).to eq 1
    end

    it 'is off by default' do
      api = described_class.new('k', 's', transport: transport)
      transport.respond(503, '')
      expect(api.url('https://example.com/a.jpg').code).to eq 503
      expect(Kernel).not_to have_received(:sleep)
    end

    it 'logs retries' do
      output = StringIO.new
      kraken.logger = Logger.new(output)
      transport.respond(503, '').respond(200, result)
      kraken.url('https://example.com/a.jpg')
      expect(output.string).to include('Kraken.io request to https://api.kraken.io/v1/url failed, retry 1 of 2 in 1.0s')
    end
  end

  describe '#async' do
    it 'runs the request in a thread and passes the response to the block' do
      transport.respond(200, result)
      thread = kraken.async.url('https://example.com/a.jpg', &:kraked_url)
      expect(thread).to be_a Thread
      expect(thread.value).to eq result['kraked_url']
    end

    it 'returns the response as the thread value without a block' do
      transport.respond(200, result)
      expect(kraken.async.upload(TEST_IMAGE).value.file_name).to eq 'header.jpg'
    end

    it 'passes errors to the block instead of raising them' do
      kraken.raise_errors = true
      transport.fail_with(Kraken::ConnectionError.new('refused'))
      response = kraken.async.user_status { |r| r }.value
      expect(response.success?).to be false
      expect(response.error).to be_a Kraken::ConnectionError
    end

    it 'stays on until #sync' do
      expect(kraken.async.async?).to be true
      expect(kraken.sync.async?).to be false
      expect(kraken.url('https://example.com/a.jpg')).to be_a Kraken::Response
    end
  end

  describe '#download' do
    let(:url) { 'https://dl.kraken.io/abc/photo.jpg' }
    let(:image) { "\xFF\xD8optimized".b }

    it 'returns the image' do
      transport.respond(200, image)
      expect(kraken.download(url)).to eq image
      expect(kraken.download(url).encoding).to eq Encoding::BINARY
      request = transport.last_request
      expect([request.verb, request.url, request.headers['User-Agent']]).to eq [:get, url, kraken.user_agent]
    end

    it 'takes a response or a Hash' do
      transport.respond(200, image).respond(200, image)
      expect(kraken.download(Kraken::Response.new('kraked_url' => url))).to eq image
      expect(kraken.download(kraked_url: url)).to eq image
    end

    it 'writes to a file, atomically' do
      Dir.mktmpdir do |dir|
        path = File.join(dir, 'photo.min.jpg')
        transport.respond(200, image)
        expect(kraken.download(url, path)).to eq path
        expect(File.binread(path)).to eq image
        expect(files_in(dir)).to eq ['photo.min.jpg']

        pathname = Pathname.new(dir).join('again.jpg')
        transport.respond_in_chunks(%w[first second third])
        expect(kraken.download(url, pathname)).to eq pathname
        expect(pathname.binread).to eq 'firstsecondthird'
      end
    end

    it 'writes to an IO' do
      io = StringIO.new(''.b)
      transport.respond_in_chunks(%w[first second])
      expect(kraken.download(url, io)).to be io
      expect(io.string).to eq 'firstsecond'
    end

    it 'raises when the image is gone and leaves no file behind' do
      Dir.mktmpdir do |dir|
        transport.respond(404, 'Not Found')
        expect { kraken.download(url, File.join(dir, 'x.jpg')) }.to raise_error(
          Kraken::NotFoundError, "Could not download #{url} (HTTP 404). Optimized images are kept for one hour only."
        )
        expect(files_in(dir)).to be_empty
      end
    end

    it 'raises even when errors are not raised for API calls' do
      transport.respond(500, '')
      expect(kraken.raise_errors).to be false
      expect { kraken.download(url) }.to raise_error(Kraken::ServerError)
    end

    it 'explains why a result has nothing to download' do
      expect do
        kraken.download('success' => false, 'message' => 'Bad')
      end.to raise_error(ArgumentError, /is an error.*Bad/)
      expect { kraken.download('success' => true, 'results' => {}) }.to raise_error(ArgumentError, /image set/)
      expect { kraken.download(id: 'abc') }.to raise_error(ArgumentError, /callback URL/)
      expect { kraken.download({}) }.to raise_error(ArgumentError, /Please provide a kraked_url/)
      expect { kraken.download('') }.to raise_error(ArgumentError, /Please provide a kraked_url/)
      expect { kraken.download(nil) }.to raise_error(ArgumentError, /Please provide a kraked_url/)
      expect(transport.requests).to be_empty
    end

    context 'with retries' do
      let(:options) { { max_retries: 1 } }

      before { allow(Kernel).to receive(:sleep) }

      it 'retries before the image starts arriving' do
        transport.fail_with(Kraken::ConnectionError.new('refused')).respond(200, image)
        expect(kraken.download(url)).to eq image
      end

      it 'does not retry once part of the image was written' do
        io = StringIO.new(''.b)
        transport.break_after(['part'], Kraken::ConnectionError.new('reset'))
        expect { kraken.download(url, io) }.to raise_error(Kraken::ConnectionError)
        expect(io.string).to eq 'part'
        expect(transport.requests.size).to eq 1
      end
    end
  end

  describe '#download_all' do
    let(:image) { 'optimized'.b }

    around do |example|
      Dir.mktmpdir do |dir|
        @dir = dir
        example.run
      end
    end

    it 'saves a single image under its file name' do
      transport.respond(200, image)
      target = File.join(@dir, 'new', 'dir')
      saved = kraken.download_all(Kraken::Response.new(result), target)
      expect(saved).to eq(nil => File.join(target, 'header.jpg'))
      expect(File.binread(saved[nil])).to eq image
    end

    it 'never writes outside the directory' do
      transport.respond(200, image).respond(200, image)
      saved = kraken.download_all({ 'kraked_url' => 'https://x/y', 'file_name' => '..\\..\\evil.jpg' }, @dir)
      expect(saved[nil]).to eq File.join(@dir, 'evil.jpg')
      saved = kraken.download_all({ kraked_url: 'https://x/y', file_name: '../..' }, Pathname.new(@dir))
      expect(saved[nil]).to eq File.join(@dir, 'image')
    end

    it 'saves every size of an image set' do
      set = {
        'success' => true,
        'file_name' => 'photo.jpg',
        'results' => {
          'small' => { 'kraked_url' => 'https://dl.kraken.io/1/photo.jpg' },
          'thumb/../x' => { kraked_url: 'https://dl.kraken.io/2/photo.jpg', file_name: 'photo.webp' },
          '..' => { 'kraked_url' => 'https://dl.kraken.io/3/photo.jpg' }
        }
      }
      3.times { transport.respond(200, image) }
      saved = kraken.download_all(set, @dir)
      expect(saved).to eq(
        'small' => File.join(@dir, 'photo-small.jpg'),
        'thumb/../x' => File.join(@dir, 'photo-thumb_.._x.webp'),
        '..' => File.join(@dir, 'photo-image.jpg')
      )
      expect(transport.requests.map(&:url)).to eq(%w[1 2 3].map { |n| "https://dl.kraken.io/#{n}/photo.jpg" })
    end

    it 'numbers the images of a results Array' do
      2.times { transport.respond(200, image) }
      set = { 'results' => [{ 'kraked_url' => 'https://x/1', 'file_name' => 'a.png' },
                            { 'kraked_url' => 'https://x/2', 'file_name' => 'a.png' }] }
      expect(kraken.download_all(set, @dir)).to eq(0 => File.join(@dir, 'a-0.png'), 1 => File.join(@dir, 'a-1.png'))
    end

    it 'checks its arguments' do
      expect { kraken.download_all('https://x/y', @dir) }.to raise_error(ArgumentError, /result Hash/)
      expect { kraken.download_all(result, '') }.to raise_error(ArgumentError, /directory/)
      expect { kraken.download_all({ 'id' => 'abc' }, @dir) }.to raise_error(ArgumentError, /callback URL/)
      expect do
        kraken.download_all({ 'results' => { 'a' => {} } }, @dir)
      end.to raise_error(ArgumentError, /"a" has no kraked_url/)
      expect do
        kraken.download_all({ 'results' => ['nope'] }, @dir)
      end.to raise_error(ArgumentError, /0 has no kraked_url/)
      expect(transport.requests).to be_empty
    end
  end
end
