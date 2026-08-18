# frozen_string_literal: true

module Atlas
  module Context
    class HeuristicTokenCounter
      CHARS_PER_TOKEN = 4

      attr_reader :chars_per_token

      def initialize
        @cache = {}
        @chars_per_token = CHARS_PER_TOKEN
      end

      def count(text, tier: nil)
        key = tier ? [tier, Digest::SHA256.hexdigest(text.to_s)] : text.to_s
        @cache[key] ||= (text.to_s.length / CHARS_PER_TOKEN.to_f).ceil
      end

      def cache_size
        @cache.size
      end
    end
  end
end

require "digest"
