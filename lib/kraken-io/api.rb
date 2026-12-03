require 'fileutils'
require 'json'
require 'securerandom'

module Kraken
  # Client for the Kraken.io image optimization API.
  #
  #   kraken = Kraken::API.new(api_key: 'key', api_secret: 'secret')
  #   result = kraken.upload('photo.jpg', lossy: true)
  #   kraken.download(result, 'photo.min.jpg') if result.success?
  class API
    DEFAULT_BASE_URL = 'https://api.kraken.io'.freeze
    DEFAULT_OPEN_TIMEOUT = 10
    # With "wait" the API keeps the connection open until the image is
    # optimized, which can take minutes for large files, PDFs and image sets.
    DEFAULT_READ_TIMEOUT = 300
    RETRY_STATUSES = [429, 500, 502, 503, 504].freeze

    OPTIONS = %i[
      api_key api_secret timeout open_timeout read_timeout sandbox
      max_retries retry_backoff raise_errors base_url user_agent
      proxy logger transport
    ].freeze

    attr_accessor :api_key, :api_secret, :sandbox, :max_retries, :retry_backoff,
                  :raise_errors, :user_agent, :logger
    attr_reader :base_url, :transport

    # Kraken::API.new(api_key: 'key', api_secret: 'secret', **options)
    # Kraken::API.new('key', 'secret', **options)
    #
    # Credentials default to the KRAKEN_API_KEY and KRAKEN_API_SECRET
    # environment variables. See the README for the other options.
    def initialize(*args)
      options = args.last.is_a?(Hash) ? symbolize_keys(args.pop) : {}
      raise ArgumentError, "wrong number of arguments (#{args.size} for 0..2)" if args.size > 2

      unknown = options.keys - OPTIONS
      raise ArgumentError, "unknown option(s): #{unknown.join(', ')}" unless unknown.empty?

      @api_key = credential(args[0] || options[:api_key], 'KRAKEN_API_KEY', 'API key')
      @api_secret = credential(args[1] || options[:api_secret], 'KRAKEN_API_SECRET', 'API secret')

      @sandbox = options.fetch(:sandbox, false)
      @max_retries = Integer(options.fetch(:max_retries, 0))
      raise ArgumentError, 'max_retries must be 0 or more' if @max_retries < 0

      @retry_backoff = options.fetch(:retry_backoff, 1.0)
      @raise_errors = options.fetch(:raise_errors, false)
      @base_url = options.fetch(:base_url, DEFAULT_BASE_URL).to_s.sub(%r{/+\z}, '')
      @user_agent = options[:user_agent] || default_user_agent
      @logger = options[:logger]
      @transport = options[:transport] || HTTP.new(
        open_timeout: options.fetch(:open_timeout, options.fetch(:timeout, DEFAULT_OPEN_TIMEOUT)),
        read_timeout: options.fetch(:read_timeout, options.fetch(:timeout, DEFAULT_READ_TIMEOUT)),
        proxy: options[:proxy]
      )
      @async = false
      @callback_url = nil
    end

    # Run the following requests in a background thread. They return the
    # Thread; the response is passed to the block. Errors are never raised
    # in async mode, the block gets a failed response instead.
    def async
      @async = true
      self
    end

    def sync
      @async = false
      self
    end

    def async?
      @async
    end

    # Use this callback_url for every request that does not set its own.
    def callback_url(url)
      @callback_url = url
      self
    end

    # Optimizes an image that is reachable by URL.
    #
    #   kraken.url('https://example.com/a.jpg', lossy: true)
    def url(image_url, params = {}, &block)
      unless image_url.is_a?(String) && !image_url.empty?
        raise ArgumentError, 'Please provide the URL of the image to optimize'
      end

      data = build_params(params)
      data['url'] = image_url
      perform(block) { post_json("#{base_url}/v1/url", data) }
    end

    # Uploads and optimizes an image.
    #
    # file is a path, a Pathname or an IO (File, StringIO, an uploaded file).
    # IOs are read but not closed. filename is the name sent to Kraken.io; it
    # defaults to the name of the file, or "image".
    #
    #   kraken.upload('photo.jpg', lossy: true)
    #   kraken.upload(StringIO.new(bytes), { lossy: true }, 'photo.jpg')
    def upload(file, params = {}, filename = nil, &block)
      upload_file = UploadFile.new(file, filename)
      data = build_params(params)
      perform(block) { post_upload(upload_file, data) }
    end

    # Account status and quota (in bytes): active, plan_name, quota_total,
    # quota_used and quota_remaining.
    def user_status(&block)
      perform(block) { fetch_user_status }
    end

    # Downloads an optimized image. Optimized images are kept for one hour
    # only, so download them instead of linking to them.
    #
    # result is a kraked_url or a response/Hash with one. destination is
    # a path (written atomically, returned), an IO (written to, returned) or
    # nil (the image is returned as a binary String).
    #
    # Downloads always raise Kraken::Error on failure.
    def download(result, destination = nil)
      kraked_url = kraked_url_from(result)

      if destination.nil?
        content = ''.b
        fetch_image(kraked_url) { |chunk| content << chunk }
        content
      elsif path?(destination)
        write_atomically(destination.to_s) do |file|
          fetch_image(kraked_url) { |chunk| file.write(chunk) }
        end
        destination
      else
        fetch_image(kraked_url) { |chunk| destination.write(chunk) }
        destination
      end
    end

    # Downloads every image of a result into directory, for single images and
    # image sets alike. Image set files are named after the original file and
    # the size id: photo-small.jpg, photo-thumb.jpg.
    #
    # Returns a Hash of size id => path. A single image has the key nil.
    def download_all(result, directory)
      result = result.to_h if result.is_a?(Response)
      raise ArgumentError, 'Please provide a result Hash or Kraken::Response' unless result.is_a?(Hash)

      result = stringify_keys(result)
      directory = directory.to_s
      raise ArgumentError, 'Please provide a directory to save the images to' if directory.empty?

      if result['kraked_url']
        FileUtils.mkdir_p(directory)
        path = File.join(directory, safe_filename(result['file_name']))
        return { nil => download(result['kraked_url'], path) }
      end
      kraked_url_from(result) unless result['results'] # raises with the reason

      FileUtils.mkdir_p(directory)
      saved = {}
      each_result(result['results']) do |id, image|
        image = stringify_keys(image.is_a?(Hash) ? image : {})
        raise ArgumentError, "Image set result #{id.inspect} has no kraked_url" unless image['kraked_url']

        name = safe_filename(image['file_name'] || result['file_name'])
        extension = File.extname(name)
        suffix = id.to_s.gsub(/[^A-Za-z0-9._-]+/, '_').gsub(/\A\.+|\.+\z/, '')
        suffix = 'image' if suffix.empty?
        path = File.join(directory, "#{File.basename(name, extension)}-#{suffix}#{extension}")
        saved[id] = download(image['kraked_url'], path)
      end
      saved
    end

    def open_timeout=(seconds)
      transport.open_timeout = seconds
    end

    def read_timeout=(seconds)
      transport.read_timeout = seconds
    end

    # Sets both timeouts. nil waits forever.
    def timeout=(seconds)
      self.open_timeout = seconds
      self.read_timeout = seconds
    end

    def inspect
      "#<#{self.class.name} api_key=#{api_key.to_s[0, 4]}... base_url=#{base_url}>"
    end

    private

    def credential(value, env_name, label)
      value = ENV.fetch(env_name, nil) if value.nil?
      raise KeyError, "Please provide a Kraken.io #{label} (or set #{env_name})" if value.nil? || value.to_s.empty?

      value
    end

    def auth
      { 'api_key' => api_key, 'api_secret' => api_secret }
    end

    def build_params(params)
      params = {} if params.nil?
      raise TypeError, "params must be a Hash, got #{params.class}" unless params.is_a?(Hash)

      data = stringify_keys(params)
      data.delete('callback_url') if data['callback_url'].nil?
      data['callback_url'] = @callback_url if @callback_url && !data.key?('callback_url')
      data['wait'] = true unless data.key?('wait') || data.key?('callback_url')
      data['dev'] = true if sandbox && !data.key?('dev')
      data['auth'] = auth
      data
    end

    def perform(block, &request)
      return run(block, &request) unless async?

      Thread.new do
        response = begin
          request.call
        rescue Kraken::Error => e
          Response.from_error(e)
        end
        block ? block.call(response) : response
      end
    end

    def run(block)
      response = begin
        yield
      rescue Kraken::Error => e
        raise if raise_errors

        Response.from_error(e)
      end
      block ? block.call(response) : response
    end

    # The API answers an unknown key or a wrong secret with 404 "User not
    # found" on this endpoint, and with 401 everywhere else.
    def fetch_user_status
      post_json("#{base_url}/user_status", 'auth' => auth)
    rescue NotFoundError => e
      raise AuthenticationError.new(e.message, status_code: e.status_code, data: e.data, response: e.response)
    end

    def post_json(url, data)
      body = JSON.generate(data)
      headers = base_headers.merge('Content-Type' => 'application/json')
      handle_response(send_request(url) { transport.request(:post, url, headers, body) })
    end

    def post_upload(upload_file, data)
      url = "#{base_url}/v1/upload"
      form = Multipart.new
      form.add_field('data', JSON.generate(data))
      form.add_file('file', upload_file.filename, upload_file.content_type, upload_file.content)
      body = form.body
      headers = base_headers.merge('Content-Type' => form.content_type)
      handle_response(send_request(url) { transport.request(:post, url, headers, body) })
    end

    def fetch_image(kraked_url)
      headers = { 'User-Agent' => user_agent }
      streamed = false
      # Once part of the image is written, a retry would write it twice.
      retryable = -> { !streamed }
      result = send_request(kraked_url, retryable) do
        transport.request(:get, kraked_url, headers) do |chunk|
          streamed = true
          yield chunk
        end
      end
      return result if result.status >= 200 && result.status < 300

      message = "Could not download #{kraked_url} (HTTP #{result.status}). " \
                'Optimized images are kept for one hour only.'
      raise Kraken.error_class_for(result.status).new(message, status_code: result.status, response: result)
    end

    # Sends the request, retrying failed connections and HTTP 429/5xx up to
    # max_retries times. Read timeouts are never retried: the API may still
    # be working on the image.
    def send_request(url, retryable = nil)
      attempt = 0
      loop do
        retry_after = nil
        begin
          result = yield
          return result unless attempt < max_retries && RETRY_STATUSES.include?(result.status)

          retry_after = retry_after_seconds(result)
        rescue HTTP::ConnectTimeout, Kraken::ConnectionError
          raise unless attempt < max_retries && (retryable.nil? || retryable.call)
        end

        delay = retry_after || (retry_backoff * (2**attempt))
        attempt += 1
        log(:warn, "Kraken.io request to #{url} failed, retry #{attempt} of #{max_retries} in #{delay.round(1)}s")
        Kernel.sleep(delay)
      end
    end

    def handle_response(result)
      data = parse_object(result.body)
      if result.status >= 200 && result.status < 300
        if data.nil?
          raise ResponseError.new(
            "Unexpected response from Kraken.io API (HTTP #{result.status}): #{excerpt(result.body) || '(empty body)'}",
            status_code: result.status, response: result
          )
        end
        return Response.new(data, result) unless data['success'] == false
      end

      message = error_message(result, data)
      log(:debug, "Kraken.io API error: HTTP #{result.status}: #{message}")
      raise Kraken.error_class_for(result.status).new(message, status_code: result.status, data: data,
                                                               response: result)
    end

    def error_message(result, data)
      if data && (data['message'] || data['error'])
        data['message'] || data['error']
      elsif data.nil? && excerpt(result.body)
        "Kraken.io API error (HTTP #{result.status}): #{excerpt(result.body)}"
      else
        "Kraken.io API error (HTTP #{"#{result.status} #{result.reason}".strip})"
      end
    end

    def parse_object(body)
      data = JSON.parse(body.to_s)
      data.is_a?(Hash) ? data : nil
    rescue JSON::ParserError
      nil
    end

    # The first 200 characters of a body, on one line. nil when it is blank.
    def excerpt(body)
      text = body.to_s.dup.force_encoding(Encoding::UTF_8).scrub.split.join(' ')
      text[0, 200] unless text.empty?
    end

    def retry_after_seconds(result)
      value = result.headers['retry-after']
      seconds = Float(value) if value
      seconds && seconds >= 0 ? seconds : nil
    rescue ArgumentError
      nil
    end

    def kraked_url_from(result)
      return result if result.is_a?(String) && !result.empty?

      result = result.to_h if result.is_a?(Response)
      raise ArgumentError, 'Please provide a kraked_url or a result that contains one' unless result.is_a?(Hash)

      result = stringify_keys(result)
      return result['kraked_url'] if result['kraked_url'].is_a?(String) && !result['kraked_url'].empty?

      reason =
        if result['success'] == false
          "This result is an error, there is nothing to download: #{result['message']}"
        elsif result.key?('results')
          'This is an image set: download each image of result.results, or use download_all'
        elsif result.key?('id')
          'This result has no kraked_url yet. With callback_url the optimized image is sent to your ' \
            'callback URL: download it from the result posted there.'
        else
          'Please provide a kraked_url or a result that contains one'
        end
      raise ArgumentError, reason
    end

    def each_result(results, &block)
      if results.is_a?(Hash)
        results.each(&block)
      else
        Array(results).each_with_index { |image, index| yield index, image }
      end
    end

    def write_atomically(path, &block)
      temp = File.join(File.dirname(File.expand_path(path)), ".kraken-#{SecureRandom.hex(8)}.part")
      begin
        File.open(temp, File::WRONLY | File::CREAT | File::EXCL | File::BINARY, &block)
        File.rename(temp, path)
      ensure
        FileUtils.rm_f(temp)
      end
    end

    # Pathname has #write too, so check for paths before IOs.
    def path?(value)
      value.is_a?(String) || (defined?(Pathname) && value.is_a?(Pathname))
    end

    def safe_filename(name)
      name = name.to_s.tr('\\', '/').split('/').last.to_s
      ['', '.', '..'].include?(name) ? UploadFile::DEFAULT_FILENAME : name
    end

    def base_headers
      { 'User-Agent' => user_agent, 'Accept' => 'application/json' }
    end

    def default_user_agent
      "kraken-ruby/#{VERSION} (Ruby/#{RUBY_VERSION}; +https://github.com/kraken-io/kraken-ruby)"
    end

    def log(level, message)
      logger.send(level, message) if logger
    end

    def stringify_keys(hash)
      result = {}
      hash.each { |key, value| result[key.to_s] = value }
      result
    end

    def symbolize_keys(hash)
      result = {}
      hash.each { |key, value| result[key.to_sym] = value }
      result
    end
  end
end
