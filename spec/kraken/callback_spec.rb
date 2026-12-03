require 'spec_helper'

RSpec.describe 'Kraken.parse_callback' do
  let(:result) do
    {
      'id' => '18fede37617a787649c3f60b9f1f280d',
      'success' => true,
      'file_name' => 'header.jpg',
      'saved_bytes' => 159_162,
      'kraked_url' => 'https://dl.kraken.io/18fede37617a787649c3f60b9f1f280d/header.jpg'
    }
  end

  it 'decodes a JSON result' do
    response = Kraken.parse_callback(JSON.generate(result), 'application/json')
    expect(response).to be_a Kraken::Response
    expect(response.to_h).to eq result
  end

  it 'recognizes JSON without a content type' do
    expect(Kraken.parse_callback("  #{JSON.generate(result)}\n").kraked_url).to eq result['kraked_url']
  end

  it 'reads the body from an IO, like a Rack request body' do
    body = StringIO.new(JSON.generate(result).b)
    expect(Kraken.parse_callback(body, 'application/json; charset=utf-8').id).to eq result['id']
  end

  it 'decodes a form-encoded result' do
    body = 'id=18fede&success=true&file_name=my+photo.jpg&saved_bytes=159162&delta=-3&ok=false&code=12a'
    response = Kraken.parse_callback(body, 'application/x-www-form-urlencoded')
    expect(response.to_h).to eq(
      'id' => '18fede', 'success' => true, 'file_name' => 'my photo.jpg', 'saved_bytes' => 159_162,
      'delta' => -3, 'ok' => false, 'code' => '12a'
    )
  end

  it 'decodes a failed result' do
    response = Kraken.parse_callback('success=false&message=Image+could+not+be+fetched')
    expect(response.success?).to be false
    expect(response.message).to eq 'Image could not be fetched'
  end

  it 'rejects bodies it cannot decode' do
    expect { Kraken.parse_callback('') }.to raise_error(ArgumentError, 'Callback body is empty')
    expect { Kraken.parse_callback(nil) }.to raise_error(ArgumentError, 'Callback body is empty')
    expect { Kraken.parse_callback('{"id":', 'application/json') }.to raise_error(ArgumentError, /not valid JSON/)
    expect { Kraken.parse_callback('[1, 2]', 'application/json') }.to raise_error(ArgumentError, /not a JSON object/)
  end
end
