# frozen_string_literal: true

module Atlas
  module Runtime
    # Operator identity used to redact first/last name (and aliases) without labels.
    PrivacyProfile = Data.define(:first_name, :last_name, :aliases) do
      MIN_TOKEN_LENGTH = 2

      def self.from_hash(hash)
        h = hash.is_a?(Hash) ? hash.transform_keys(&:to_sym) : {}
        new(
          first_name: h[:first_name].to_s.strip,
          last_name: h[:last_name].to_s.strip,
          aliases: Array(h[:aliases]).map { |a| a.to_s.strip }.reject(&:empty?)
        )
      end

      def empty?
        first_name.empty? && last_name.empty? && aliases.empty?
      end

      def to_h
        {
          first_name: first_name,
          last_name: last_name,
          aliases: aliases
        }
      end

      # Synthetic rules, longest phrases first so "Jean Dupont" wins over "Jean".
      def to_rules
        phrases.map.with_index do |phrase, index|
          token_id = rule_id_for(phrase, index)
          PrivacyRule.from_hash(
            id: token_id,
            category: "pii",
            label: "Personal profile: #{phrase}",
            enabled: true,
            pattern: word_pattern(phrase),
            flags: "i",
            replacement: "[REDACTED:#{token_id}]"
          )
        end
      end

      # Token → original phrase for PostLlmReveal (display only).
      def reveal_map
        phrases.map.with_index do |phrase, index|
          ["[REDACTED:#{rule_id_for(phrase, index)}]", phrase]
        end.to_h
      end

      private

      def phrases
        ordered = []
        ordered << full_name if full_name
        ordered << reversed_name if reversed_name
        ordered << first_name if usable?(first_name)
        ordered << last_name if usable?(last_name)
        aliases.each { |a| ordered << a if usable?(a) }
        ordered.uniq { |p| p.downcase }
      end

      def full_name
        return nil unless usable?(first_name) && usable?(last_name)

        "#{first_name} #{last_name}"
      end

      def reversed_name
        return nil unless usable?(first_name) && usable?(last_name)

        "#{last_name} #{first_name}"
      end

      def usable?(token)
        token.to_s.strip.length >= MIN_TOKEN_LENGTH
      end

      def word_pattern(phrase)
        parts = phrase.split(/\s+/).map { |p| Regexp.escape(p) }
        inner = parts.join('\s+')
        "(?<![\\p{L}\\p{N}_])#{inner}(?![\\p{L}\\p{N}_])"
      end

      def rule_id_for(phrase, index)
        if full_name && phrase.casecmp?(full_name)
          "profile_full_name"
        elsif reversed_name && phrase.casecmp?(reversed_name)
          "profile_full_name_rev"
        elsif phrase.casecmp?(first_name)
          "profile_first_name"
        elsif phrase.casecmp?(last_name)
          "profile_last_name"
        else
          "profile_alias_#{index}"
        end
      end
    end
  end
end
