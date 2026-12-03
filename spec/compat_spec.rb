require 'spec_helper'

# Code written for kraken-io 0.1.x, as in its README, keeps working.
RSpec.describe 'Compatibility with 0.1.x' do
  let(:server) { StubServer.new.start }
  let(:kraken) do
    Kraken::API.new(api_key: StubServer::API_KEY, api_secret: StubServer::API_SECRET, base_url: server.url)
  end

  after { server.stop }

  it 'optimizes by URL and checks data.success' do
    data = kraken.url('http://image-url.com/file.jpg')
    expect(data.success).to be true
    expect(data.kraked_url).to start_with server.url
    expect(data.code).to eq 200
  end

  it 'uploads with string option keys' do
    data = kraken.upload(TEST_IMAGE, 'lossy' => true)
    expect(data.success).to be true
    expect(JSON.parse(server.requests.first.form['data'].body)).to include('lossy' => true)
  end

  it 'returns the error message instead of raising' do
    kraken = Kraken::API.new(api_key: 'wrong', api_secret: 'x', base_url: server.url)
    data = kraken.url('http://image-url.com/file.jpg')
    expect(data.success).to be false
    expect(data.message).to start_with 'Unknown API Key'
  end

  it 'sets a callback_url for all requests' do
    kraken.callback_url('http://awesome-website.com/kraken_results')
    expect(kraken.url('http://awesome-website.com/images/header.jpg').id).to match(/\A\h{32}\z/)
  end

  it 'runs async with a block' do
    thread = kraken.async.url('http://image-url.com/file.jpg', &:kraked_url)
    expect(thread.value).to start_with server.url
  end

  it 'raises KeyError without credentials' do
    expect { Kraken::API.new(api_secret: 2) }.to raise_error KeyError
    expect { Kraken::API.new(api_key: 2) }.to raise_error KeyError
  end

  it 'still has Kraken::API::VERSION and Response#original_response' do
    expect(Kraken::API::VERSION).to eq Kraken::VERSION
    expect(kraken.user_status.original_response).to be_a Net::HTTPOK
  end
end
