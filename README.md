Official Kraken.io library for Ruby
===================================

[![CI](https://github.com/kraken-io/kraken-ruby/actions/workflows/ci.yml/badge.svg)](https://github.com/kraken-io/kraken-ruby/actions/workflows/ci.yml)
[![Gem Version](https://img.shields.io/gem/v/kraken-io.svg)](https://rubygems.org/gems/kraken-io)

Plug into the power and speed of the [Kraken.io](https://kraken.io/) Image Optimizer from Ruby: optimize, resize and convert JPEG, PNG, GIF, SVG, WebP, AVIF, HEIC and PDF files, generate image sets, and push the results straight to S3, Google Cloud Storage, Azure, Rackspace or SoftLayer.

* [Installation](#installation)
* [Quick start](#quick-start)
* [Authentication](#authentication)
* [Optimizing images](#optimizing-images)
  * [From a URL](#from-a-url)
  * [By uploading](#by-uploading)
  * [Downloading the result](#downloading-the-result)
* [Wait or callback](#wait-or-callback)
* [Optimization options](#optimization-options)
  * [Lossy optimization and quality](#lossy-optimization-and-quality)
  * [Resizing](#resizing)
  * [Image sets (multiple sizes in one request)](#image-sets-multiple-sizes-in-one-request)
  * [Converting to WebP, AVIF and other formats](#converting-to-webp-avif-and-other-formats)
  * [Metadata, orientation and chroma subsampling](#metadata-orientation-and-chroma-subsampling)
  * [PDF compression](#pdf-compression)
* [External storage](#external-storage)
* [Account status](#account-status)
* [Sandbox mode](#sandbox-mode)
* [Error handling](#error-handling)
* [Timeouts, retries, proxies and logging](#timeouts-retries-proxies-and-logging)
* [Background requests](#background-requests)
* [Upgrading from 0.1.x](#upgrading-from-01x)
* [Development](#development)
* [License](#license---mit)

## Installation

Add the gem to your Gemfile:

```ruby
gem 'kraken-io'
```

and run `bundle install`, or install it yourself with `gem install kraken-io`.

Supported Ruby versions: **2.1 to 4.0**. The gem has no dependencies outside the Ruby standard library.

## Quick start

```ruby
require 'kraken-io'

kraken = Kraken::API.new(api_key: 'your-api-key', api_secret: 'your-api-secret')

result = kraken.upload('photo.jpg', lossy: true)

if result.success?
  puts "Saved #{result.saved_bytes} bytes"
  kraken.download(result, 'photo.min.jpg')
else
  puts "Failed: #{result.message}"
end
```

## Authentication

Sign up for the [Kraken API](https://kraken.io/plans/) and find your **API Key** and **API Secret** under [API Credentials](https://kraken.io/account/api-credentials).

Pass them to the client, or set the `KRAKEN_API_KEY` and `KRAKEN_API_SECRET` environment variables and create the client without them:

```ruby
kraken = Kraken::API.new(api_key: 'your-api-key', api_secret: 'your-api-secret')
kraken = Kraken::API.new('your-api-key', 'your-api-secret')
kraken = Kraken::API.new # reads KRAKEN_API_KEY and KRAKEN_API_SECRET
```

A missing key or secret raises `KeyError`. `Kraken::Client` is another name for `Kraken::API`.

## Optimizing images

Every call returns a `Kraken::Response`. Read the fields as methods or with `[]`, with string or symbol keys, or turn the response into a Hash:

```ruby
result.success?        # => true
result.kraked_url      # => "https://dl.kraken.io/..."
result[:kraked_url]    # same
result.to_h            # => { "success" => true, "file_name" => "header.jpg", ... }
result.code            # => 200 (HTTP status)
```

Options are a Hash with string or symbol keys. If you give neither `wait` nor `callback_url`, the client sends `wait: true`, so the result comes back right away. See [Wait or callback](#wait-or-callback).

### From a URL

The image must be reachable from the internet. HTTP Basic Auth credentials can be part of the URL (`https://user:pass@example.com/image.jpg`).

```ruby
result = kraken.url('https://example.com/images/header.jpg', lossy: true)

result.success       # => true
result.file_name     # => "header.jpg"
result.original_size # => 324520
result.kraked_size   # => 165358
result.saved_bytes   # => 159162
result.kraked_url    # => "https://dl.kraken.io/d1aacd2a2280c2ffc7b4906a09f78f46/header.jpg"
```

If Kraken.io cannot make the image smaller, `success` is still `true` and `saved_bytes` is `0`.

### By uploading

`upload` takes a path, a `Pathname`, or anything with a `read` method: an open `File`, a `StringIO`, a `Tempfile`, or a file uploaded to your Rails or Rack app.

```ruby
kraken.upload('/path/to/file.jpg', lossy: true)
kraken.upload(Pathname.new('file.jpg'))
kraken.upload(params[:image], lossy: true)                  # Rails: keeps the original file name
kraken.upload(StringIO.new(image_bytes), { lossy: true }, 'logo.png') # name the file

File.open('file.jpg', 'rb') { |file| kraken.upload(file) }
```

The file name sent to Kraken.io is taken from the path or the uploaded file, or from the third argument. IOs are read but not closed.

### Downloading the result

Optimized images stay on Kraken.io servers **for one hour only**. Download them instead of linking to them:

```ruby
result = kraken.url('https://example.com/image.jpg', lossy: true)

kraken.download(result, 'image.min.jpg')    # save to a file (written atomically)
data = kraken.download(result)              # or get the image as a binary String
kraken.download(result.kraked_url, io)      # or write it to an IO
```

`download` raises a `Kraken::Error` if the image cannot be downloaded, for example `Kraken::NotFoundError` after the hour has passed.

With `callback_url` the first response only contains an `id`. Download the image from the result that is posted to your callback URL, as shown below.

## Wait or callback

* **`wait: true`** keeps the connection open until the image is optimized and returns the result.
* **`callback_url`** returns immediately with an `id`. When the optimization is done, Kraken.io POSTs the result to your URL. Kraken.io recommends this for large files and image sets.

```ruby
result = kraken.url('https://example.com/image.jpg', callback_url: 'https://your.site/kraken', json: true)
result.id # => "18fede37617a787649c3f60b9f1f280d"
```

To use the same callback URL for every request of a client:

```ruby
kraken.callback_url('https://your.site/kraken')
```

With `json: true` the result is POSTed as JSON (recommended). Otherwise it is form-encoded. `Kraken.parse_callback` reads both and returns a `Kraken::Response`:

```ruby
# Rails
class KrakenController < ApplicationController
  skip_forgery_protection

  def create
    result = Kraken.parse_callback(request.raw_post, request.content_type)
    if result.success?
      kraken.download(result, Rails.root.join('public', 'images', result.file_name))
    end
    head :ok
  end
end

# Sinatra
post '/kraken' do
  result = Kraken.parse_callback(request.body, request.content_type)
  # ...
end
```

## Optimization options

All options of the [Kraken.io API](https://kraken.io/docs/getting-started) can be passed as they are. The most useful ones are below.

### Lossy optimization and quality

By default Kraken.io optimizes losslessly. Lossy optimization saves up to 90% of the file size with hardly any visible difference. `quality` (1-100) is used only together with `lossy`:

```ruby
kraken.upload('photo.jpg', lossy: true)
kraken.upload('photo.jpg', lossy: true, quality: 75)
```

### Resizing

```ruby
kraken.upload('photo.jpg', resize: { width: 800, height: 600, strategy: 'auto' })
```

| Strategy | Parameters | Result |
|---|---|---|
| `exact` | `width`, `height` | Exact size, aspect ratio not kept |
| `portrait` | `height` | Exact height, width follows the aspect ratio |
| `landscape` | `width` | Exact width, height follows the aspect ratio |
| `auto` | `width`, `height` | `portrait` or `landscape`, whichever fits |
| `fit` | `width`, `height`, `crop_mode` | Crops and resizes to fill the box |
| `crop` | `width`, `height`, `crop_mode`, `x`, `y`, `scale` | Crops to the exact size |
| `square` | `size` | A square of `size` pixels |
| `fill` | `width`, `height`, `background` | Fits the image and fills the rest with `background` |

`crop_mode` is one of `c` (default), `n`, `ne`, `e`, `se`, `s`, `sw`, `w`, `nw` (or `t`, `tr`, `r`, `br`, `b`, `bl`, `l`, `tl`). Add `enhance: true` to sharpen heavily downsized images. `portrait`, `landscape` and `auto` never enlarge an image. See the [image resizing docs](https://kraken.io/docs/image-resizing).

### Image sets (multiple sizes in one request)

Pass an Array of up to 10 resize objects, each with a unique `id`. Each object can override `lossy`, `quality` and `sampling_scheme`:

```ruby
result = kraken.upload('photo.jpg', lossy: true, resize: [
  { id: 'small', strategy: 'landscape', width: 320 },
  { id: 'medium', strategy: 'landscape', width: 800 },
  { id: 'thumb', strategy: 'square', size: 100, quality: 60 },
  { id: 'original', strategy: 'none' }
])

result.results.each do |id, image|
  kraken.download(image, "photo-#{id}.jpg")
end

# or save every size at once: photo-small.jpg, photo-medium.jpg, ...
kraken.download_all(result, 'images/')
```

`download_all` works for single images too, so it can handle any result, for example in a callback. Every size counts against your quota.

### Converting to WebP, AVIF and other formats

```ruby
kraken.upload('photo.jpg', lossy: true, convert: { format: 'webp' })
kraken.upload('logo.png', convert: { format: 'jpeg', background: '#ffffff' })
```

`format` is one of `jpeg`, `png`, `gif`, `webp` or `avif`. `background` (HEX, `rgb()` or `rgba()`, white by default) fills transparent areas when converting to a format without transparency. `keep_extension: true` keeps the original file extension.

The older `webp: true` option still works but is deprecated. Use `convert` instead.

### Metadata, orientation and chroma subsampling

```ruby
kraken.upload('photo.jpg',
  preserve_meta: %w[profile date copyright geotag orientation],
  auto_orient: true,        # rotate according to EXIF, then strip the tag
  sampling_scheme: '4:4:4'  # JPEG chroma subsampling: 4:2:0 (default), 4:2:2, 4:4:4
)
```

All metadata is stripped by default. `preserve_meta` lists what to keep.

### PDF compression

PDFs are always compressed lossily. Kraken.io picks the settings from the content, or you can set them:

```ruby
kraken.upload('report.pdf', level: 'ebook', quality: 60, dpi: 150, downsampleType: 'bicubic')
```

* `level`: `screen`, `ebook`, `printer` or `prepress` (overrides `dpi`)
* `quality`: JPEG quality of embedded images, 1-100 (default 65)
* `dpi`: image resolution
* `downsampleType`: `bicubic`, `average` (default) or `subsample`

See the [PDF compression docs](https://kraken.io/docs/pdf-compression).

## External storage

Kraken.io can store the optimized image directly in your storage. `kraked_url` then points to the stored file. For image sets, give every resize object a `storage_path`.

**Amazon S3**: `key`, `secret` and `bucket` are required. `region` is required unless the bucket is in `us-east-1`. Optional: `path`, `acl` (`public_read` or `private`), `metadata`, `headers`, `tags`.

```ruby
kraken.upload('photo.jpg', lossy: true, s3_store: {
  key: 'your-amazon-access-key',
  secret: 'your-amazon-secret-key',
  bucket: 'destination-bucket',
  region: 'us-east-1',
  path: 'images/photo.jpg'
})
```

**Google Cloud Storage**: `bucket` and `credentials` (the service account JSON as a Hash). Optional: `path`, `acl` (`private` or `publicRead`), `metadata`.

```ruby
kraken.url('https://example.com/image.png', gcs_store: {
  bucket: 'your-bucket',
  path: 'images/image.png',
  credentials: JSON.parse(File.read('service-account.json'))
})
```

**Microsoft Azure**: `account`, `key`, `container`. Optional: `path`, `metadata`, `headers`.

```ruby
kraken.upload('photo.jpg', azure_store: {
  account: 'your-account', key: 'your-key', container: 'images', path: 'photo.jpg'
})
```

**Rackspace Cloud Files**: `user`, `key`, `container`. Optional: `region` (default `iad`), `path`, `ssl`.

```ruby
kraken.upload('photo.jpg', cf_store: { user: 'your-user', key: 'your-key', container: 'images' })
```

**SoftLayer Object Storage**: `user`, `key`, `container`, `region`. Optional: `path`, `cdn_url`.

```ruby
kraken.upload('photo.jpg', sl_store: {
  user: 'your-user', key: 'your-key', container: 'images', region: 'ams01'
})
```

## Account status

```ruby
status = kraken.user_status

status.active          # => true
status.plan_name       # => "Enterprise"
status.quota_total     # => 64424509440
status.quota_used      # => 313271610
status.quota_remaining # => 64111237830
```

Quota values are in bytes.

## Sandbox mode

In sandbox mode Kraken.io validates your request but does not optimize the image and **does not charge your quota**. The response comes back right away with made-up numbers, even when you give a `callback_url`. Use it to test your integration:

```ruby
kraken = Kraken::API.new(sandbox: true)                   # every request
kraken.url('https://example.com/image.jpg', dev: true)    # one request
```

## Error handling

By default a failed call returns a response with `success?` false, like earlier versions of the gem:

```ruby
result = kraken.url('https://example.com/missing.jpg')
unless result.success?
  puts result.message # => "Image could not be fetched"
  puts result.code    # => 422
  result.error        # => #<Kraken::ValidationError: ...>
end
```

Create the client with `raise_errors: true` to get exceptions instead. They all derive from `Kraken::Error`:

| Exception | When |
|---|---|
| `Kraken::BadRequestError` | HTTP 400: the request is not valid JSON |
| `Kraken::AuthenticationError` | HTTP 401: wrong API key or secret |
| `Kraken::PaymentRequiredError` | HTTP 402: the account is overdue |
| `Kraken::AccountSuspendedError` | HTTP 403: the account is suspended |
| `Kraken::NotFoundError` | HTTP 404: e.g. an optimized image that has expired |
| `Kraken::FileTooLargeError` | HTTP 413: the file is too large for your plan |
| `Kraken::UnsupportedMediaTypeError` | HTTP 415: unsupported file type |
| `Kraken::ValidationError` | HTTP 422: wrong or missing option, or the image URL could not be fetched |
| `Kraken::RateLimitError` | HTTP 429: too many requests |
| `Kraken::ServerError` | HTTP 5xx: a problem on the Kraken.io side, safe to retry |
| `Kraken::APIError` | Base class of all of the above, and any other API error |
| `Kraken::ConnectionError` | The API could not be reached |
| `Kraken::TimeoutError` | The API did not answer in time |
| `Kraken::ResponseError` | The API answered with something that is not JSON |

```ruby
kraken = Kraken::API.new(raise_errors: true)

begin
  kraken.url('https://example.com/missing.jpg')
rescue Kraken::ValidationError => e
  puts "Check the request: #{e.message}"
rescue Kraken::APIError => e
  puts "API error #{e.status_code}: #{e.message} #{e.data.inspect}"
rescue Kraken::Error => e
  puts "Could not talk to Kraken.io: #{e.message}"
end
```

Mistakes in your own code (a missing file, an empty URL, options that are not a Hash) always raise `ArgumentError`, `TypeError` or `Errno::ENOENT`.

## Timeouts, retries, proxies and logging

```ruby
kraken = Kraken::API.new(
  open_timeout: 10,    # seconds to connect (default 10)
  read_timeout: 600,   # seconds to wait for the result (default 300)
  max_retries: 3,      # retry HTTP 429/5xx and failed connections (default 0)
  retry_backoff: 1.0,  # 1s, 2s, 4s, ... or what the Retry-After header says
  proxy: 'http://user:pass@proxy.local:3128', # default: the http_proxy environment variable
  logger: Rails.logger # retries are logged as warnings, API errors as debug messages
)

kraken.timeout = 600   # change both timeouts later; nil waits without a limit
```

Retries are off by default because a request that reached the API may be optimized and charged twice. Read timeouts are never retried, since the API may still be working on the image. Uploads are sent complete on every attempt.

`base_url` and `user_agent` can be changed too, for example to point the client at a test server.

## Background requests

`async` runs the following requests of a client in a background thread. They return the `Thread` and pass the response to the block. In async mode errors are never raised: the block gets a failed response instead.

```ruby
thread = kraken.async.url('https://example.com/image.jpg') do |result|
  puts result.success? ? result.kraked_url : result.message
end

thread.join  # wait for it, if you need to
kraken.sync  # back to normal requests
```

For many images, a job queue (Sidekiq, Active Job, ...) or the `callback_url` option is usually the better choice.

## Upgrading from 0.1.x

Most code written for 0.1.x works unchanged with 0.2.0:

* `Kraken::API.new(api_key: ..., api_secret: ...)`, `url`, `upload`, `callback_url`, `async`/`sync` and block calls still work.
* Failed calls still return a response with `success` false and a `message`. `data.success`, `data.kraked_url`, `data.id` and the other fields work as before.

What changed:

* Ruby 2.1 or newer is required.
* The gem has no dependencies any more: `httparty`, `multipart-post`, `activesupport` and `json` are no longer installed with it, and requiring it no longer loads the ActiveSupport core extensions (`Hash#with_indifferent_access`, ...). If your app used one of them only through this gem, add it to your Gemfile.
* `Kraken::API` no longer includes HTTParty, so its class methods (`Kraken::API.base_uri`, `.post`, `.default_options`, ...) are gone. Use the `base_url:` option to point the client at another server.
* A response is a `Kraken::Response` rather than a wrapped HTTParty or Net::HTTP response. `code` is always an Integer, `[]` reads the API fields (not HTTP headers), `headers` is a Hash, and `original_response` returns the `Net::HTTPResponse`. The HTTP helpers of those classes (`ok?`, `response`, `request`, ...) are gone, and `success?` now means the API call succeeded, not just that the HTTP status was 2xx.
* Network errors and timeouts no longer raise `SocketError`, `Errno::*` or `Net::*Timeout`: they return a failed response, or raise `Kraken::ConnectionError` / `Kraken::TimeoutError` with `raise_errors: true`.
* `async` calls return the `Thread` instead of `nil`, and no longer change `Thread.abort_on_exception` for the whole process. When a request fails, the block is now called with the failed response; before, the error was lost and the block was not called.
* The client waits up to 300 seconds for an answer instead of the 60 seconds of Net::HTTP.
* An explicit `wait: false` is sent as given instead of being replaced with `wait: true`.
* Unknown options to `Kraken::API.new` raise `ArgumentError`, so a typo like `timout:` does not go unnoticed.

New: Ruby 2.1 to 4.0 support, `download`, `download_all`, `user_status`, `Kraken.parse_callback`, `sandbox`, `raise_errors` with typed exceptions, timeouts, retries, proxies, logging, credentials from environment variables, uploads from IOs and Rails uploads, and image sets.

## Development

The specs need no API keys and no network access.

```bash
bundle install
bundle exec rake            # specs
bundle exec rake coverage   # specs with 100% line and branch coverage required
bundle exec rake lint       # RuboCop
scripts/test-matrix.sh      # every supported Ruby (2.1 - 4.0), in the official Docker images
```

The suite has three layers:

* `spec/kraken/`: unit specs against an in-memory transport (`spec/support/fake_transport.rb`).
* `spec/integration_spec.rb`, `spec/compat_spec.rb` and `spec/kraken/http_spec.rb`: real HTTP against a local stub of the Kraken.io API (`spec/support/stub_server.rb`) for uploads, downloads, timeouts, retries, broken connections and error pages.
* `spec/live_spec.rb`: the real API, skipped unless `KRAKEN_LIVE=1`. Not part of CI; run it locally.

To run the live specs, put your credentials in a `.env` file (it is git-ignored) or export them:

```bash
cat > .env <<'EOF'
KRAKEN_API_KEY=your-api-key
KRAKEN_API_SECRET=your-api-secret
EOF

bundle exec rake live                      # sandbox mode: does not charge your quota
KRAKEN_LIVE_FULL=1 bundle exec rake live   # also one real optimization and download (charged)
```

### Releasing

1. Set the version in `lib/kraken-io/version.rb` and move the changes in `CHANGELOG.md` under that version.
2. Merge to `master`.
3. Publish a GitHub Release with the tag `vX.Y.Z`. The `Publish to RubyGems` workflow runs the specs, builds the gem and pushes it with RubyGems trusted publishing.

## LICENSE - MIT

Copyright (c) 2013-2026 Nekkra UG

Permission is hereby granted, free of charge, to any person
obtaining a copy of this software and associated documentation
files (the "Software"), to deal in the Software without
restriction, including without limitation the rights to use,
copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the
Software is furnished to do so, subject to the following
conditions:

The above copyright notice and this permission notice shall be
included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES
OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
OTHER DEALINGS IN THE SOFTWARE.
