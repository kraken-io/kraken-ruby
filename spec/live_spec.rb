require 'spec_helper'

# Specs against the real Kraken.io API. Skipped unless KRAKEN_LIVE=1.
# Credentials come from KRAKEN_API_KEY and KRAKEN_API_SECRET, or the .env
# file in the project root.
#
# Optimizations run in sandbox mode ("dev": true): the API validates them
# but does not optimize the image or charge the quota. KRAKEN_LIVE_FULL=1
# also runs one real (charged) optimization and downloads it.
DotEnv.load if ENV['KRAKEN_LIVE'] == '1'

RSpec.describe 'The live Kraken.io API', live: true do
  let(:image_url) { 'https://assets.kraken.io/assets/images/index-results/05-original.jpg' }
  let(:test_jpg) { File.join(FIXTURES, 'test.jpg') }
  let(:kraken) { Kraken::API.new(sandbox: true, max_retries: 2, raise_errors: true) }

  before do
    skip 'KRAKEN_API_KEY and KRAKEN_API_SECRET are not set' unless ENV['KRAKEN_API_KEY'] && ENV['KRAKEN_API_SECRET']
  end

  def expect_optimization(result)
    expect(result.success).to be(true), result.inspect
    expect(result.file_name).to be_a String
    [result.original_size, result.kraked_size, result.saved_bytes].each { |size| expect(size).to be_a Integer }
    expect(result.kraked_url).to start_with 'http'
  end

  it 'reads the account status' do
    status = kraken.user_status
    expect(status.success).to be true
    expect([true, false]).to include status.active
    expect(status.plan_name).to be_a String
    [status.quota_total, status.quota_used, status.quota_remaining].each { |quota| expect(quota).to be_a Integer }
  end

  it 'optimizes by URL' do
    expect_optimization(kraken.url(image_url, lossy: true))
  end

  it 'uploads a file' do
    result = kraken.upload(test_jpg, lossy: true, resize: { width: 200, strategy: 'landscape' })
    expect_optimization(result)
    expect(result.file_name).to eq 'test.jpg'
  end

  it 'uploads an IO with a file name' do
    result = File.open(test_jpg, 'rb') { |file| kraken.upload(StringIO.new(file.read), {}, 'from-io.jpg') }
    expect_optimization(result)
    expect(result.file_name).to eq 'from-io.jpg'
  end

  it 'creates image sets' do
    result = kraken.upload(test_jpg, resize: [
                             { id: 'small', strategy: 'landscape', width: 100 },
                             { id: 'square', strategy: 'square', size: 64 }
                           ])
    expect(result.success).to be true
    expect(result.results.size).to eq 2
  end

  # In sandbox mode the API answers right away with a made-up result, even
  # when a callback_url is given.
  it 'accepts a callback_url' do
    result = kraken.url(image_url, callback_url: 'https://example.com/kraken-callback', json: true)
    expect(result.success?).to be true
  end

  it 'rejects wrong credentials' do
    api = Kraken::API.new('wrong-key', 'wrong-secret', raise_errors: true)
    expect { api.user_status }.to raise_error(Kraken::AuthenticationError)
    expect { api.url(image_url) }.to raise_error(Kraken::AuthenticationError, /Unknown API Key/)
    expect { api.upload(test_jpg) }.to raise_error(Kraken::AuthenticationError)

    result = Kraken::API.new('wrong-key', 'wrong-secret').url(image_url)
    expect([result.success?, result.code]).to eq [false, 401]
  end

  it 'rejects invalid options' do
    expect { kraken.url(image_url, resize: { strategy: 'no-such-strategy' }) }.to raise_error(
      Kraken::ValidationError, /Resize strategy must be one of/
    )
    expect { kraken.url(image_url, wait: false) }.to raise_error(Kraken::ValidationError, /callback_url or wait/)
  end

  it 'optimizes and downloads for real', if: ENV['KRAKEN_LIVE_FULL'] == '1' do
    api = Kraken::API.new(max_retries: 2, raise_errors: true)
    result = api.upload(test_jpg, lossy: true)
    expect_optimization(result)
    Dir.mktmpdir do |dir|
      path = api.download(result, File.join(dir, 'test.min.jpg'))
      expect(File.size(path)).to eq result.kraked_size
      expect(File.binread(path, 2)).to eq "\xFF\xD8".b
    end
  end
end
