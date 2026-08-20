# frozen_string_literal: true

module Atlas
  module Memory
    class HashEmbedding
      DIMENSIONS = 8

      def dimensions
        DIMENSIONS
      end

      def embed(text)
        digest = Digest::SHA256.hexdigest(text.to_s)
        digest.chars.each_slice(4).take(DIMENSIONS).map do |chunk|
          chunk.join.hex / 65_535.0
        end
      end
    end
  end
end

require "digest"
