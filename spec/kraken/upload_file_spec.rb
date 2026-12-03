require 'spec_helper'
require 'tempfile'

RSpec.describe Kraken::UploadFile do
  it 'reads a path' do
    file = described_class.new(TEST_IMAGE)
    expect(file.filename).to eq 'test.gif'
    expect(file.content).to eq File.binread(TEST_IMAGE)
    expect(file.content.encoding).to eq Encoding::BINARY
  end

  it 'reads a Pathname' do
    expect(described_class.new(Pathname.new(TEST_IMAGE)).filename).to eq 'test.gif'
  end

  it 'reads an IO from its current position' do
    io = StringIO.new('skip-image')
    io.read(5)
    expect(described_class.new(io).content).to eq 'image'
  end

  it 'names an IO after its path, its original file name or "image"' do
    Tempfile.open(['upload', '.png']) do |tempfile|
      expect(described_class.new(tempfile).filename).to eq File.basename(tempfile.path)
    end
    uploaded = Struct.new(:original_filename, :path) do
      def read
        'bytes'
      end
    end
    expect(described_class.new(uploaded.new('photo.jpg', '/tmp/RackMultipart123')).filename).to eq 'photo.jpg'
    expect(described_class.new(uploaded.new(nil, '/tmp/RackMultipart123')).filename).to eq 'RackMultipart123'
    expect(described_class.new(uploaded.new(nil, nil)).filename).to eq 'image'
    expect(described_class.new(StringIO.new('x')).filename).to eq 'image'
  end

  it 'prefers the given file name' do
    expect(described_class.new(TEST_IMAGE, 'other.png').filename).to eq 'other.png'
  end

  it 'treats an IO that returns nil as empty' do
    expect(described_class.new(StringIO.new('')).content).to eq ''
    io = Object.new
    def io.read; end
    expect(described_class.new(io).content).to eq ''
  end

  it 'guesses the content type from the file name' do
    {
      'a.JPG' => 'image/jpeg', 'a.jpeg' => 'image/jpeg', 'a.png' => 'image/png', 'a.gif' => 'image/gif',
      'a.svg' => 'image/svg+xml', 'a.webp' => 'image/webp', 'a.avif' => 'image/avif', 'a.heic' => 'image/heic',
      'a.pdf' => 'application/pdf', 'a.tiff' => 'image/tiff', 'a.xyz' => 'application/octet-stream',
      'noext' => 'application/octet-stream'
    }.each do |name, type|
      expect(described_class.new(StringIO.new(''), name).content_type).to eq type
    end
  end

  it 'raises for paths it cannot read and other objects' do
    expect { described_class.new('') }.to raise_error(ArgumentError, /path to the image/)
    expect { described_class.new('/no/such/file.jpg') }.to raise_error(Errno::ENOENT)
    expect { described_class.new(FIXTURES) }.to raise_error(Errno::EISDIR)
    expect { described_class.new(42) }.to raise_error(TypeError, /file must be a path or an IO, got (Integer|Fixnum)/)
  end
end
