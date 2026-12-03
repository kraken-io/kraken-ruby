require 'spec_helper'

RSpec.describe Kraken::Multipart do
  subject(:form) { described_class.new('BOUNDARY') }

  it 'builds a multipart body' do
    form.add_field('data', '{"wait":true}').add_file('file', 'a.png', 'image/png', "\x89PNG\x00".b)
    expect(form.content_type).to eq 'multipart/form-data; boundary=BOUNDARY'
    expect(form.body).to eq(
      "--BOUNDARY\r\n" \
      "Content-Disposition: form-data; name=\"data\"\r\n\r\n" \
      "{\"wait\":true}\r\n" \
      "--BOUNDARY\r\n" \
      "Content-Disposition: form-data; name=\"file\"; filename=\"a.png\"\r\n" \
      "Content-Type: image/png\r\n\r\n" \
      "\x89PNG\x00\r\n" \
      "--BOUNDARY--\r\n".b
    )
    expect(form.body.encoding).to eq Encoding::BINARY
  end

  it 'uses a random boundary by default' do
    first = described_class.new
    expect(first.boundary).to match(/\A----KrakenRuby\h{24}\z/)
    expect(described_class.new.boundary).not_to eq first.boundary
  end

  it 'escapes quotes and line breaks in file names' do
    form.add_file('file', "a\"b\r\n.jpg", 'image/jpeg', '')
    expect(form.body).to include('filename="a%22b.jpg"')
  end

  it 'adds an RFC 5987 file name for names that are not ASCII' do
    form.add_file('file', 'fotoğraf çok güzel.jpg', 'image/jpeg', '')
    part = MultipartParser.parse(form.body, form.content_type)['file']
    expect(part.filename_star).to eq "UTF-8''foto%C4%9Fraf%20%C3%A7ok%20g%C3%BCzel.jpg"
    expect(part.filename.force_encoding(Encoding::UTF_8)).to eq 'fotoğraf çok güzel.jpg'
  end
end
