# frozen_string_literal: true

module Atlas
  module Runtime
    PrivacyRule = Data.define(:id, :category, :label, :enabled, :pattern, :flags, :replacement) do
      def self.from_hash(hash)
        h = hash.transform_keys(&:to_sym)
        new(
          id: h.fetch(:id).to_s,
          category: (h[:category] || "custom").to_s,
          label: (h[:label] || h[:id]).to_s,
          enabled: h.fetch(:enabled, true) != false,
          pattern: h.fetch(:pattern).to_s,
          flags: h[:flags].to_s,
          replacement: h[:replacement]
        )
      end

      def to_h
        {
          id: id,
          category: category,
          label: label,
          enabled: enabled,
          pattern: pattern,
          flags: flags,
          replacement: replacement
        }.compact
      end

      def regexp
        opts = 0
        opts |= Regexp::IGNORECASE if flags.to_s.include?("i")
        opts |= Regexp::MULTILINE if flags.to_s.include?("m")
        Regexp.new(pattern, opts)
      rescue RegexpError
        nil
      end
    end
  end
end
