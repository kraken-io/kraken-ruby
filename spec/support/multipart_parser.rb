# Just enough multipart/form-data parsing to check what the client sends.
module MultipartParser
  Part = Struct.new(:name, :filename, :filename_star, :content_type, :body)

  def self.parse(body, content_type)
    boundary = content_type[/boundary=(\S+)/, 1] or raise ArgumentError, 'no boundary'
    body = body.dup.force_encoding(Encoding::BINARY)
    sections = body.split("--#{boundary}".b)
    raise ArgumentError, 'missing closing boundary' unless sections.last == "--\r\n".b

    parts = {}
    sections[1..-2].each do |section|
      head, content = section.sub(/\A\r\n/n, '').split("\r\n\r\n".b, 2)
      part = Part.new
      part.name = head[/ name="([^"]*)"/n, 1]
      part.filename = head[/ filename="([^"]*)"/n, 1]
      part.filename_star = head[/ filename\*=([^;\r\n]*)/n, 1]
      part.content_type = head[/^Content-Type: (.*)$/n, 1]
      part.body = content.chomp("\r\n".b)
      parts[part.name] = part
    end
    parts
  end
end
