require 'spec_helper'
require 'zlib'

RSpec.describe Kraken::HTTP do
  let(:server) { StubServer.new.start }
  let(:http) { described_class.new(open_timeout: 2, read_timeout: 2) }
  let(:json) { { 'Content-Type' => 'application/json' } }

  after { server.stop }

  it 'sends a request and reads the answer' do
    server.enqueue(status: 201, body: { 'ok' => true }, headers: { 'X-Test' => 'yes' })
    result = http.request(:post, "#{server.url}/v1/url?x=1", json.merge('User-Agent' => 'spec'), '{"a":1}')

    expect(result.status).to eq 201
    expect(result.reason).to eq 'Stub'
    expect(result.headers).to include('x-test' => 'yes', 'content-type' => 'application/json')
    expect(result.body).to eq '{"ok":true}'
    expect(result.raw).to be_a Net::HTTPResponse
    request = server.last_request
    expect([request.verb, request.path, request.body]).to eq ['POST', '/v1/url?x=1', '{"a":1}']
    expect(request.headers['user-agent']).to eq 'spec'
  end

  it 'streams the body of a successful answer to the block' do
    server.enqueue(body: 'x' * 100_000)
    chunks = []
    result = http.request(:get, "#{server.url}/file") { |chunk| chunks << chunk }
    expect(chunks.join).to eq 'x' * 100_000
    expect(result.body).to be_nil
  end

  it 'keeps the body of an error answer' do
    server.enqueue(status: 404, body: 'gone')
    expect { |block| expect(http.request(:get, "#{server.url}/file", &block).body).to eq 'gone' }.not_to yield_control
  end

  it 'raises ConnectionError when nothing listens' do
    port = TCPServer.open('127.0.0.1', 0) { |s| s.addr[1] }
    expect { http.request(:get, "http://127.0.0.1:#{port}/") }.to raise_error(
      Kraken::ConnectionError, /Could not connect to 127.0.0.1: .*\(Errno::ECONNREFUSED\)/
    )
  end

  it 'raises ConnectionError when the connection breaks' do
    server.enqueue(hang_up: true)
    expect { http.request(:post, "#{server.url}/v1/url", json, '{}') }.to raise_error(Kraken::ConnectionError)
  end

  it 'raises ConnectionError for a body shorter than its Content-Length' do
    truncated = "HTTP/1.1 200 OK\r\nContent-Length: 100\r\n\r\npartial"
    server.enqueue(raw: truncated)
    expect { http.request(:get, "#{server.url}/file") { |chunk| chunk } }.to raise_error(
      Kraken::ConnectionError, /connection closed after 7 of 100 bytes \(Kraken::HTTP::BrokenBody\)/
    )
    server.enqueue(raw: truncated.sub('200 OK', '500 Oops'))
    expect { http.request(:get, "#{server.url}/file") }.to raise_error(Kraken::ConnectionError, /7 of 100/)
  end

  it 'never yields the body twice when the connection breaks' do
    server.enqueue(raw: "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n7\r\npartial\r\n")
    chunks = []
    expect { http.request(:get, "#{server.url}/file") { |chunk| chunks << chunk } }.to raise_error(Kraken::ConnectionError)
    expect(chunks).to eq ['partial']
  end

  # Before Ruby 3.x, Net::HTTP sends a GET again when the connection breaks
  # while the body is read, and yields the new answer to the same block.
  it 'stops when Net::HTTP retries a GET by itself' do
    allow_any_instance_of(Net::HTTP).to receive(:request) do |_http, _request, &block|
      broken = Net::HTTPOK.new('1.1', '200', 'OK')
      allow(broken).to receive(:read_body).and_raise(EOFError)
      begin
        block.call(broken)
      rescue EOFError
        block.call(Net::HTTPOK.new('1.1', '200', 'OK'))
      end
    end
    expect { http.request(:get, "#{server.url}/file") { |chunk| chunk } }.to raise_error(
      Kraken::ConnectionError, /connection broke while reading the answer/
    )
  end

  it 'decodes a compressed body' do
    gzipped = StringIO.new(''.b)
    Zlib::GzipWriter.wrap(gzipped) { |gz| gz.write('{"ok":true}') }
    server.enqueue(body: gzipped.string, headers: { 'Content-Encoding' => 'gzip' })
    expect(http.request(:get, "#{server.url}/file").body).to eq '{"ok":true}'
  end

  it 'raises TimeoutError when the answer is late' do
    http.read_timeout = 0.2
    server.enqueue(delay: 1)
    expect { http.request(:post, "#{server.url}/v1/url", json, '{}') }.to raise_error(
      an_instance_of(Kraken::TimeoutError).and(having_attributes(message: /Timed out waiting for 127.0.0.1/))
    )
  end

  it 'raises ConnectTimeout when connecting is slow' do
    allow_any_instance_of(Net::HTTP).to receive(:start).and_raise(Net::OpenTimeout, 'execution expired')
    expect { http.request(:get, 'https://api.kraken.io/') }.to raise_error(
      Kraken::HTTP::ConnectTimeout, 'Timed out connecting to api.kraken.io: execution expired'
    )
  end

  describe 'connection settings' do
    def connection(url)
      http.send(:connection, URI.parse(url))
    end

    it 'verifies TLS and applies the timeouts' do
      connection = connection('https://api.kraken.io/v1/url')
      expect(connection.use_ssl?).to be true
      expect(connection.verify_mode).to eq OpenSSL::SSL::VERIFY_PEER
      expect([connection.open_timeout, connection.read_timeout]).to eq [2, 2]
      expect(connection.write_timeout).to eq 2 if connection.respond_to?(:write_timeout)
      expect(connection('http://localhost:3000/').use_ssl?).to be false
    end

    it 'works with the Net::HTTP of older Rubies' do
      old_http = Struct.new(:use_ssl, :verify_mode, :open_timeout, :read_timeout).new
      configured = http.send(:configure, old_http, URI.parse('https://api.kraken.io/'))
      expect(configured.to_a).to eq [true, OpenSSL::SSL::VERIFY_PEER, 2, 2]
    end

    it 'uses the proxy from the environment by default' do
      expect(http.send(:proxy_args)).to eq [:ENV]
    end

    it 'uses a proxy URL' do
      http.proxy = 'http://us%40er:p%3Ass@proxy.local:3128'
      expect(http.send(:proxy_args)).to eq ['proxy.local', 3128, 'us@er', 'p:ss']
      http.proxy = URI.parse('http://proxy.local:8080')
      expect(http.send(:proxy_args)).to eq ['proxy.local', 8080, nil, nil]
      connection = connection('https://api.kraken.io/')
      expect([connection.proxy_address, connection.proxy_port]).to eq ['proxy.local', 8080]
    end
  end
end
