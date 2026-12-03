require 'spec_helper'
require 'logger'

# The client against a local stub of the Kraken.io API, over real HTTP.
RSpec.describe 'Kraken::API with the stub API' do
  let(:server) { StubServer.new.start }
  let(:options) { {} }
  let(:kraken) do
    Kraken::API.new(StubServer::API_KEY, StubServer::API_SECRET,
                    { base_url: server.url, open_timeout: 2, read_timeout: 5 }.merge(options))
  end

  after { server.stop }

  it 'optimizes an image by URL and downloads it' do
    result = kraken.url('https://example.com/images/header.jpg', lossy: true)
    expect(result.success?).to be true
    expect(result.file_name).to eq 'header.jpg'
    expect(result.saved_bytes).to eq StubServer::REMOTE_IMAGE.bytesize - result.kraked_size
    expect(server.requests.first.json).to include('lossy' => true, 'wait' => true,
                                                  'url' => 'https://example.com/images/header.jpg')
    expect(kraken.download(result)).to eq StubServer::REMOTE_IMAGE.byteslice(0, result.kraked_size)
  end

  it 'uploads a file and saves the result' do
    result = kraken.upload(File.join(FIXTURES, 'test.jpg'), 'lossy' => true, 'quality' => 80)
    expect(result.file_name).to eq 'test.jpg'
    expect(result.original_size).to eq File.size(File.join(FIXTURES, 'test.jpg'))

    form = server.requests.first.form
    expect(JSON.parse(form['data'].body)).to include('lossy' => true, 'quality' => 80, 'wait' => true)
    expect(form['file'].content_type).to eq 'image/jpeg'
    expect(form['file'].body).to eq File.binread(File.join(FIXTURES, 'test.jpg'))

    Dir.mktmpdir do |dir|
      path = kraken.download(result, File.join(dir, 'test.min.jpg'))
      expect(File.size(path)).to eq result.kraked_size
    end
  end

  it 'uploads an IO with a file name' do
    result = kraken.upload(StringIO.new('fake png'), {}, 'logo.png')
    expect(result.file_name).to eq 'logo.png'
    expect(server.requests.first.form['file'].body).to eq 'fake png'
  end

  it 'downloads every size of an image set' do
    result = kraken.upload(TEST_IMAGE, resize: [
                             { id: 'small', strategy: 'landscape', width: 100 },
                             { id: 'thumb', strategy: 'square', size: 50 }
                           ])
    expect(result.results.keys).to eq %w[small thumb]
    Dir.mktmpdir do |dir|
      saved = kraken.download_all(result, dir)
      expect(saved.values.map { |path| File.basename(path) }).to eq %w[test-small.gif test-thumb.gif]
    end
  end

  it 'returns the id in callback mode' do
    result = kraken.url('https://example.com/a.jpg', callback_url: 'https://my.site/kraken', json: true)
    expect(result.id).to match(/\A\h{32}\z/)
    expect(result.success?).to be true
    expect { kraken.download(result) }.to raise_error(ArgumentError, /callback URL/)
  end

  it 'reads the account status' do
    status = kraken.user_status
    expect([status.active, status.plan_name, status.quota_remaining]).to eq [true, 'Enterprise', 600]
  end

  it 'reports wrong credentials' do
    api = Kraken::API.new('wrong', 'credentials', base_url: server.url)
    result = api.url('https://example.com/a.jpg')
    expect(result.success?).to be false
    expect(result.code).to eq 401
    expect(result.message).to start_with 'Unknown API Key'

    api.raise_errors = true
    expect { api.user_status }.to raise_error(Kraken::AuthenticationError, 'User not found') { |error|
      expect(error.status_code).to eq 404
    }
  end

  it 'reports a missing wait or callback_url' do
    result = kraken.url('https://example.com/a.jpg', wait: false)
    expect(result.error).to be_a Kraken::ValidationError
    expect(result.message).to eq 'You need to specify one of callback_url or wait flags'
  end

  it 'describes an HTML error page' do
    server.enqueue(status: 502, body: "<html><body><h1>502 Bad Gateway</h1>\n</body></html>")
    result = kraken.url('https://example.com/a.jpg')
    expect(result.error).to be_a Kraken::ServerError
    expect(result.message).to eq 'Kraken.io API error (HTTP 502): <html><body><h1>502 Bad Gateway</h1> </body></html>'
  end

  it 'reports an expired download' do
    expect { kraken.download("#{server.url}/dl/expired/a.jpg") }.to raise_error(Kraken::NotFoundError, /one hour/)
  end

  context 'with retries' do
    let(:options) { { max_retries: 2, retry_backoff: 0.01, logger: Logger.new(StringIO.new) } }

    it 'retries a busy API and re-sends the whole upload' do
      server.enqueue(status: 503, body: '').enqueue(status: 429, body: {}, headers: { 'Retry-After' => '0' })
      result = kraken.upload(File.join(FIXTURES, 'test.jpg'))
      expect(result.success?).to be true
      bodies = server.requests.map { |request| request.form['file'].body }
      expect(bodies.size).to eq 3
      expect(bodies.uniq).to eq [File.binread(File.join(FIXTURES, 'test.jpg'))]
    end

    it 'retries a dropped connection' do
      server.enqueue(hang_up: true)
      expect(kraken.user_status.success?).to be true
      expect(server.requests.size).to eq 2
    end

    it 'does not retry a read timeout' do
      kraken.read_timeout = 0.2
      server.enqueue(delay: 1)
      result = kraken.url('https://example.com/a.jpg')
      expect(result.error).to be_a Kraken::TimeoutError
      expect(server.requests.size).to eq 1
    end
  end

  it 'runs requests in the background' do
    thread = kraken.async.url('https://example.com/a.jpg', &:file_name)
    expect(thread.value).to eq 'a.jpg'
  end
end
