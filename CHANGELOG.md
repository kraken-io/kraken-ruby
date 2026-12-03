# Changelog

## 0.2.0 (unreleased)

Most code written for 0.1.x works unchanged. See "Changed" below and "Upgrading from 0.1.x" in the README.

### Added
- Support for Ruby 2.1 to 4.0, tested on every version.
- `user_status`: account status and quota.
- `download`: save an optimized image to a path (atomically) or an IO, or get it as a String. Takes a `kraked_url`, a response or a Hash.
- `download_all`: save every image of a result, image sets included.
- `Kraken.parse_callback`: decode the result POSTed to `callback_url`, both JSON and form-encoded.
- `upload` takes paths, `Pathname`s and any IO (File, StringIO, Tempfile, Rails/Rack uploads), with an optional file name.
- `sandbox: true` sends `"dev": true` (validated but not optimized or charged).
- Credentials from the `KRAKEN_API_KEY` and `KRAKEN_API_SECRET` environment variables, and as positional arguments.
- `raise_errors: true` with typed exceptions per HTTP status (`AuthenticationError`, `ValidationError`, `ServerError`, ...), all deriving from `Kraken::Error`, with `status_code`, `message` and `data`.
- Timeouts (`open_timeout`, `read_timeout`, `timeout`), opt-in retries (`max_retries`, `retry_backoff`, `Retry-After`), `proxy`, `logger`, `base_url` and `user_agent`.
- `Kraken::Response` reads any field as a method or with `[]`, and has `success?`, `to_h`, `code`, `headers` and `error`.
- Specs: unit specs, integration specs against a local stub API, and opt-in live specs. 100% line and branch coverage. GitHub Actions CI and release workflow.

### Fixed
- Uploads sent the content type `file` for every image and leaked a file descriptor per upload.
- A non-JSON answer (an HTML error page, an empty body) raised `JSON::ParserError`. It is now reported with its status and an excerpt.
- `upload` and `url` returned different response types: `code` was a String for uploads and `response['kraked_url']` read an HTTP header.
- `async` changed `Thread.abort_on_exception` for the whole process and lost errors silently: the block was never called for a failed request.
- `wait: false` was replaced with `wait: true`, and `callback_url: nil` sent neither `wait` nor a callback.
- `user_status` answers unknown credentials with HTTP 404; this is now reported as `AuthenticationError`.
- A download cut short by the network is reported as `Kraken::ConnectionError` instead of saving a truncated image.
- The multipart helper defined a top-level `HTTPMultiPart` module and used the deprecated `UploadIO` constant of multipart-post.

### Changed
- Ruby 2.1 or newer is required.
- No runtime dependencies: `httparty`, `multipart-post`, `activesupport` and `json` were dropped in favour of the standard library. Requiring the gem no longer loads the ActiveSupport core extensions.
- `Kraken::API` no longer includes HTTParty: its class methods (`base_uri`, `post`, `default_options`, ...) are gone. Use the `base_url:` option.
- Responses are `Kraken::Response` objects instead of wrapped HTTParty/Net::HTTP responses. `code` is always an Integer, `[]` reads API fields, `headers` is a Hash, the HTTP helpers (`ok?`, `response`, `request`, ...) are gone, and `success?` means the API call succeeded.
- Network errors return a failed response (or raise `Kraken::ConnectionError`/`Kraken::TimeoutError` with `raise_errors: true`) instead of raising `SocketError`, `Errno::*` or `Net::*Timeout`.
- `async` calls return the `Thread` instead of `nil`.
- Unknown options to `Kraken::API.new` raise `ArgumentError`.
- The User-Agent is now `kraken-ruby/<version> (Ruby/<version>; +https://github.com/kraken-io/kraken-ruby)`.
- Default timeouts: 10 seconds to connect (Net::HTTP: 60, none before Ruby 2.3) and 300 seconds for the answer (Net::HTTP: 60).

## 0.1.3

- Send `Content-Type: application/json` with URL requests.
- Fix `callback_url` given as an option.
