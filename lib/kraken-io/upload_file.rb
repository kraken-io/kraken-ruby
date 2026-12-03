module Kraken
  # The file argument of API#upload: a path, a Pathname, or anything with
  # #read (File, StringIO, Tempfile, a Rails/Rack uploaded file).
  class UploadFile
    DEFAULT_FILENAME = 'image'.freeze

    CONTENT_TYPES = {
      'jpg' => 'image/jpeg', 'jpeg' => 'image/jpeg', 'jpe' => 'image/jpeg',
      'png' => 'image/png', 'gif' => 'image/gif', 'svg' => 'image/svg+xml',
      'webp' => 'image/webp', 'avif' => 'image/avif', 'heic' => 'image/heic',
      'heif' => 'image/heif', 'bmp' => 'image/bmp', 'tif' => 'image/tiff',
      'tiff' => 'image/tiff', 'ico' => 'image/x-icon', 'pdf' => 'application/pdf'
    }.freeze

    attr_reader :filename, :content

    def initialize(file, filename = nil)
      if file.is_a?(String) || (defined?(Pathname) && file.is_a?(Pathname))
        path = file.to_s
        raise ArgumentError, 'Please provide a path to the image' if path.empty?

        @content = File.binread(path)
        default_name = File.basename(path)
      elsif file.respond_to?(:read)
        @content = file.read.to_s
        default_name = io_name(file)
      else
        raise TypeError, "file must be a path or an IO, got #{file.class}"
      end
      @filename = filename || default_name || DEFAULT_FILENAME
    end

    def content_type
      CONTENT_TYPES[File.extname(filename).downcase.sub('.', '')] || 'application/octet-stream'
    end

    private

    def io_name(io)
      return io.original_filename if io.respond_to?(:original_filename) && io.original_filename

      path = io.respond_to?(:path) ? io.path : nil
      File.basename(path.to_s) if path
    end
  end
end
