require 'spec_helper'

RSpec.describe Kraken::Error do
  it 'keeps the message, status, data and response' do
    error = Kraken::ValidationError.new('Bad option', status_code: 422, data: { 'x' => 1 }, response: :http)
    expect(error.message).to eq 'Bad option'
    expect([error.status_code, error.data, error.response]).to eq [422, { 'x' => 1 }, :http]
  end

  it 'works without details' do
    error = Kraken::ConnectionError.new('refused')
    expect([error.status_code, error.data, error.response]).to eq [nil, nil, nil]
    expect(error.to_h).to eq('success' => false, 'message' => 'refused')
  end

  it 'turns into an API error answer' do
    error = Kraken::APIError.new('Nope', status_code: 401,
                                         data: { 'success' => false, 'message' => 'old', 'extra' => 1 })
    expect(error.to_h).to eq('success' => false, 'message' => 'Nope', 'extra' => 1, 'status_code' => 401)
  end

  it 'has one base class' do
    [Kraken::APIError, Kraken::ResponseError, Kraken::ConnectionError, Kraken::TimeoutError].each do |klass|
      expect(klass.ancestors).to include(Kraken::Error, StandardError)
    end
    expect(Kraken::ServerError.ancestors).to include(Kraken::APIError)
    expect(Kraken::HTTP::ConnectTimeout.ancestors).to include(Kraken::TimeoutError)
  end

  describe '.error_class_for' do
    it 'maps HTTP statuses' do
      expect(Kraken.error_class_for(401)).to eq Kraken::AuthenticationError
      expect(Kraken.error_class_for(429)).to eq Kraken::RateLimitError
      expect(Kraken.error_class_for(500)).to eq Kraken::ServerError
      expect(Kraken.error_class_for(599)).to eq Kraken::ServerError
      expect(Kraken.error_class_for(409)).to eq Kraken::APIError
      expect(Kraken.error_class_for(200)).to eq Kraken::APIError
      expect(Kraken.error_class_for(nil)).to eq Kraken::APIError
    end
  end
end
