require 'spec_helper'

RSpec.describe Kraken::Response do
  let(:data) do
    {
      'success' => true,
      'file_name' => 'header.jpg',
      'original_size' => 324_520,
      'kraked_size' => 165_358,
      'saved_bytes' => 159_162,
      'kraked_url' => 'https://dl.kraken.io/ecdfa5c55d5668b1b5fe9e420554c4ee/header.jpg',
      'custom' => 'value'
    }
  end
  let(:http) { Kraken::HTTP::Result.new(200, 'OK', { 'content-type' => 'application/json' }, JSON.generate(data), :raw) }

  subject(:response) { described_class.new(data, http) }

  it 'reads the fields as methods' do
    expect(response.success).to be true
    expect(response.file_name).to eq 'header.jpg'
    expect(response.original_size).to eq 324_520
    expect(response.kraked_size).to eq 165_358
    expect(response.saved_bytes).to eq 159_162
    expect(response.kraked_url).to eq data['kraked_url']
  end

  it 'returns nil for known fields the answer does not have' do
    expect(response.id).to be_nil
    expect(response.message).to be_nil
    expect(response.results).to be_nil
    expect(response.quota_remaining).to be_nil
  end

  it 'reads any other key as a method' do
    expect(response.custom).to eq 'value'
    expect(response).to respond_to(:custom)
    expect(response).not_to respond_to(:missing)
    expect { response.missing }.to raise_error(NoMethodError)
    expect { response.custom(1) }.to raise_error(NoMethodError)
  end

  it 'reads keys as strings or symbols' do
    expect(response[:file_name]).to eq 'header.jpg'
    expect(response['file_name']).to eq 'header.jpg'
    expect(response.fetch(:saved_bytes)).to eq 159_162
    expect(response.fetch(:missing, 0)).to eq 0
    expect(response.fetch(:missing, &:upcase)).to eq 'MISSING'
    expect { response.fetch(:missing) }.to raise_error(KeyError)
    expect(response.key?(:success)).to be true
    expect(response.key?('nope')).to be false
    expect(response.include?(:custom)).to be true
    expect(response.keys).to eq data.keys
  end

  it 'stores symbol keys as strings' do
    expect(described_class.new(success: true, id: 'abc').to_h).to eq('success' => true, 'id' => 'abc')
  end

  it 'converts to a Hash and JSON' do
    expect(response.to_h).to eq data
    expect(response.to_hash).to eq data
    expect(response.parsed_response).to eq data
    response.to_h['success'] = false
    expect(response.success).to be true
    expect(JSON.parse(response.to_json)).to eq data
    expect(JSON.generate('result' => response)).to eq JSON.generate('result' => data)
  end

  describe '#success?' do
    it 'is false only for errors' do
      expect(response.success?).to be true
      expect(described_class.new('id' => 'abc').success?).to be true
      expect(described_class.new('success' => false).success?).to be false
    end
  end

  it 'reads the message of an error from "message" or "error"' do
    expect(described_class.new('message' => 'Nope').message).to eq 'Nope'
    expect(described_class.new('error' => 'Nope').message).to eq 'Nope'
  end

  it 'exposes the HTTP answer' do
    expect(response.code).to eq 200
    expect(response.status_code).to eq 200
    expect(response.headers).to eq('content-type' => 'application/json')
    expect(response.body).to eq http.body
    expect(response.original_response).to eq :raw
  end

  it 'works without an HTTP answer' do
    response = described_class.new('success' => true)
    expect(response.code).to be_nil
    expect(response.headers).to eq({})
    expect(response.body).to eq '{"success":true}'
    expect(response.original_response).to be_nil
    expect(response.error).to be_nil
    expect(described_class.new.to_h).to eq({})
    expect(described_class.new(nil).to_h).to eq({})
  end

  it 'builds a failed response from an error' do
    error = Kraken::RateLimitError.new('Slow down', status_code: 429, data: { 'success' => false }, response: http)
    response = described_class.from_error(error)
    expect(response.to_h).to eq('success' => false, 'message' => 'Slow down', 'status_code' => 429)
    expect(response.code).to eq 200 # from the HTTP answer it carries
    expect(response.error).to be error
    expect(described_class.from_error(Kraken::ConnectionError.new('refused')).code).to be_nil
  end

  it 'still accepts an HTTP response object, like 0.1.x' do
    legacy = Struct.new(:body).new('{"success":true,"kraked_url":"https://x/y"}')
    response = described_class.new(legacy)
    expect(response.kraked_url).to eq 'https://x/y'
    expect(response.body).to eq legacy.body
  end

  it 'compares with responses and Hashes' do
    expect(response).to eq described_class.new(data)
    expect(response).to eq data
    expect(response).not_to eq described_class.new('success' => false)
  end

  it 'has a readable #inspect' do
    expect(described_class.new('id' => 'abc').inspect).to eq "#<Kraken::Response #{{ 'id' => 'abc' }.inspect}>"
    expect(response.to_s).to eq response.inspect
  end
end
