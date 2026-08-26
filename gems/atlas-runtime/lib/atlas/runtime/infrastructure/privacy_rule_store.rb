# frozen_string_literal: true

require "fileutils"
require "json"
require "yaml"

module Atlas
  module Runtime
    # Persists privacy redaction rules to config/privacy.yml and/or Sequel.
    class PrivacyRuleStore
      TABLE = :privacy_rules
      SETTINGS = :privacy_settings
      RELATIVE_PATH = "config/privacy.yml"

      DEFAULT_CONFIG = {
        enabled: true,
        store: "file",
        default_replacement: "[REDACTED:{id}]",
        profile: { first_name: "", last_name: "", aliases: [] },
        rules: []
      }.freeze

      def initialize(config_root: Dir.pwd, db: nil)
        @config_root = config_root
        @db = db
        @cache = nil
        migrate! if @db
      end

      def reload!
        @cache = nil
        self
      end

      def config
        @cache ||= load_config
      end

      def enabled?
        config[:enabled] != false
      end

      def store_backend
        (config[:store] || "file").to_s
      end

      def rules
        Array(config[:rules]).map { |r| PrivacyRule.from_hash(r) }
      end

      def profile
        PrivacyProfile.from_hash(config[:profile] || {})
      end

      # Configured regex rules + synthetic personal-name rules from profile.
      def effective_rules
        rules + profile.to_rules
      end

      def reveal_map
        profile.reveal_map
      end

      def default_replacement
        (config[:default_replacement] || "[REDACTED:{id}]").to_s
      end

      def file_path
        File.join(@config_root, RELATIVE_PATH)
      end

      def save!(payload)
        normalized = normalize_config(payload)
        backend = (normalized[:store] || "file").to_s
        case backend
        when "db"
          raise "database unavailable for privacy store" unless @db

          write_db!(normalized)
        else
          write_file!(normalized.merge(store: "file"))
          mark_settings_file! if @db && @db.table_exists?(SETTINGS)
        end
        @cache = normalized.merge(store: backend == "db" ? "db" : "file")
        @cache
      end

      def seed_from_file!
        data = read_file_config
        return config unless @db

        write_db!(data) if db_empty?
        reload!
        config
      end

      def preview(text)
        RedactMessages.new(rules: effective_rules, default_replacement: default_replacement).redact_text(text)
      end

      def reveal(text)
        RevealMessages.new(reveal_map: reveal_map).reveal_text(text)
      end

      private

      def load_config
        backend = preferred_backend
        if backend == "db" && @db
          seed_db_if_empty!
          return read_db_config
        end

        read_file_config
      end

      def preferred_backend
        hint = ENV.fetch("ATLAS_PRIVACY_STORE", nil)
        return hint if hint && !hint.empty?

        if @db && @db.table_exists?(SETTINGS)
          row = @db[SETTINGS].first
          return "db" if row && row[:store].to_s == "db"
        end

        if File.file?(file_path)
          raw = YAML.safe_load_file(file_path) || {}
          privacy = raw["privacy"] || raw[:privacy] || raw
          store = privacy["store"] || privacy[:store]
          return store.to_s if store && !store.to_s.empty?
        end

        "file"
      rescue StandardError
        "file"
      end

      def mark_settings_file!
        now = Time.now.utc
        if @db[SETTINGS].where(id: "default").count.positive?
          @db[SETTINGS].where(id: "default").update(store: "file", updated_at: now)
        else
          @db[SETTINGS].insert(
            id: "default",
            enabled: true,
            store: "file",
            default_replacement: "[REDACTED:{id}]",
            profile_json: "{}",
            updated_at: now
          )
        end
      rescue StandardError
        nil
      end

      def read_file_config
        return DEFAULT_CONFIG.dup.merge(rules: [], profile: empty_profile) unless File.file?(file_path)

        raw = YAML.safe_load_file(file_path) || {}
        privacy = raw["privacy"] || raw[:privacy] || raw
        normalize_config(privacy)
      rescue StandardError
        DEFAULT_CONFIG.dup.merge(rules: [], profile: empty_profile)
      end

      def write_file!(normalized)
        dir = File.dirname(file_path)
        FileUtils.mkdir_p(dir) unless Dir.exist?(dir)
        payload = { "privacy" => deep_stringify(normalized) }
        File.write(file_path, YAML.dump(payload))
      end

      def migrate!
        @db.create_table?(SETTINGS) do
          String :id, primary_key: true, size: 32
          TrueClass :enabled, null: false, default: true
          String :store, null: false, default: "db"
          String :default_replacement, null: false, default: "[REDACTED:{id}]"
          String :profile_json, text: true, null: false, default: "{}"
          DateTime :updated_at, null: false
        end
        ensure_column!(SETTINGS, :profile_json, String, text: true, null: false, default: "{}")
        @db.create_table?(TABLE) do
          String :id, primary_key: true, size: 64
          String :category, null: false, default: "custom"
          String :label, null: false
          TrueClass :enabled, null: false, default: true
          String :pattern, text: true, null: false
          String :flags, null: false, default: ""
          String :replacement, text: true
          Integer :position, null: false, default: 0
          DateTime :updated_at, null: false
        end
      end

      def ensure_column!(table, name, type, **opts)
        return if @db[table].columns.include?(name)

        @db.add_column(table, name, type, opts)
      rescue StandardError
        nil
      end

      def db_empty?
        @db[TABLE].count.zero?
      end

      def seed_db_if_empty!
        return unless db_empty?

        write_db!(read_file_config.merge(store: "db"))
      end

      def read_db_config
        settings = @db[SETTINGS].first || {}
        rules = @db[TABLE].order(:position, :id).all.map do |row|
          {
            id: row[:id],
            category: row[:category],
            label: row[:label],
            enabled: row[:enabled],
            pattern: row[:pattern],
            flags: row[:flags].to_s,
            replacement: row[:replacement]
          }.compact
        end
        {
          enabled: settings.fetch(:enabled, true),
          store: settings.fetch(:store, "db").to_s,
          default_replacement: settings.fetch(:default_replacement, "[REDACTED:{id}]"),
          profile: parse_profile_json(settings[:profile_json]),
          rules: rules
        }
      end

      def write_db!(normalized)
        now = Time.now.utc
        @db.transaction do
          @db[SETTINGS].where(id: "default").delete
          @db[SETTINGS].insert(
            id: "default",
            enabled: normalized[:enabled] != false,
            store: "db",
            default_replacement: normalized[:default_replacement].to_s,
            profile_json: JSON.generate(deep_stringify(normalized[:profile] || empty_profile)),
            updated_at: now
          )

          @db[TABLE].delete
          Array(normalized[:rules]).each_with_index do |rule, index|
            r = rule.transform_keys(&:to_sym)
            @db[TABLE].insert(
              id: r[:id].to_s,
              category: (r[:category] || "custom").to_s,
              label: (r[:label] || r[:id]).to_s,
              enabled: r.fetch(:enabled, true) != false,
              pattern: r[:pattern].to_s,
              flags: r[:flags].to_s,
              replacement: r[:replacement],
              position: index,
              updated_at: now
            )
          end
        end
        normalized.merge(store: "db")
      end

      def normalize_config(raw)
        h = raw.is_a?(Hash) ? raw.transform_keys(&:to_sym) : {}
        rules = Array(h[:rules]).map do |rule|
          r = rule.transform_keys(&:to_sym)
          {
            id: r[:id].to_s,
            category: (r[:category] || "custom").to_s,
            label: (r[:label] || r[:id]).to_s,
            enabled: r.fetch(:enabled, true) != false,
            pattern: r[:pattern].to_s,
            flags: r[:flags].to_s,
            replacement: r[:replacement]
          }.compact
        end
        {
          enabled: h.fetch(:enabled, true) != false,
          store: (h[:store] || "file").to_s,
          default_replacement: (h[:default_replacement] || "[REDACTED:{id}]").to_s,
          profile: PrivacyProfile.from_hash(h[:profile] || {}).to_h,
          rules: rules
        }
      end

      def empty_profile
        { first_name: "", last_name: "", aliases: [] }
      end

      def parse_profile_json(raw)
        return empty_profile if raw.nil? || raw.to_s.strip.empty?

        parsed = JSON.parse(raw.to_s)
        PrivacyProfile.from_hash(parsed).to_h
      rescue StandardError
        empty_profile
      end

      def deep_stringify(value)
        case value
        when Hash
          value.to_h.transform_keys(&:to_s).transform_values { |v| deep_stringify(v) }
        when Array
          value.map { |v| deep_stringify(v) }
        else
          value
        end
      end
    end
  end
end
