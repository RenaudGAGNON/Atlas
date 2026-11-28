# frozen_string_literal: true

module Atlas
  module Gateway
    # Value object for an inbound Discord image attachment.
    class ImageAttachment
      IMAGE_CONTENT_TYPES = %w[
        image/png
        image/jpeg
        image/jpg
        image/gif
        image/webp
        image/bmp
      ].freeze

      IMAGE_EXTENSIONS = %w[
        .png .jpg .jpeg .gif .webp .bmp
      ].freeze

      attr_reader :url, :filename, :content_type, :size, :id

      def initialize(url:, filename: nil, content_type: nil, size: nil, id: nil)
        @url = url.to_s
        @filename = filename.to_s
        @content_type = content_type.to_s
        @size = size&.to_i
        @id = id&.to_s
      end

      def self.from_h(hash)
        data = hash.transform_keys(&:to_sym)
        new(
          url: data[:url],
          filename: data[:filename],
          content_type: data[:content_type],
          size: data[:size],
          id: data[:id]
        )
      end

      def self.image?(filename:, content_type: nil)
        type = (content_type.to_s.downcase.split(";", 2).first || "").strip
        return true if IMAGE_CONTENT_TYPES.include?(type)
        return true if type.start_with?("image/")

        ext = File.extname(filename.to_s).downcase
        IMAGE_EXTENSIONS.include?(ext)
      end

      def image?
        self.class.image?(filename: filename, content_type: content_type)
      end

      def to_h
        {
          id: id,
          url: url,
          filename: filename,
          content_type: content_type,
          size: size
        }.compact
      end
    end
  end
end
