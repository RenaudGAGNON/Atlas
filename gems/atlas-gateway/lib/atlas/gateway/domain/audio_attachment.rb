# frozen_string_literal: true

module Atlas
  module Gateway
    # Value object for an inbound Discord audio attachment / voice message.
    class AudioAttachment
      AUDIO_CONTENT_TYPES = %w[
        audio/ogg
        audio/mpeg
        audio/mp3
        audio/mp4
        audio/m4a
        audio/wav
        audio/x-wav
        audio/webm
        audio/flac
        audio/aac
        video/webm
      ].freeze

      AUDIO_EXTENSIONS = %w[
        .ogg .oga .mp3 .mp4 .m4a .wav .webm .flac .aac .opus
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

      def self.audio?(filename:, content_type: nil)
        type = (content_type.to_s.downcase.split(";", 2).first || "").strip
        return true if AUDIO_CONTENT_TYPES.include?(type)
        return true if type.start_with?("audio/")

        ext = File.extname(filename.to_s).downcase
        AUDIO_EXTENSIONS.include?(ext)
      end

      def audio?
        self.class.audio?(filename: filename, content_type: content_type)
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
