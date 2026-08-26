# frozen_string_literal: true

module Atlas
  module Runtime
    # Deterministic pre_llm_call hook: redact PII / secrets before provider call.
    module PreLlmRedaction
      module_function

      def call(payload, store: nil)
        store ||= default_store
        return payload unless store&.enabled?

        messages = payload[:messages] || payload["messages"]
        return payload if messages.nil?

        redactor = RedactMessages.new(
          rules: store.effective_rules,
          default_replacement: store.default_replacement
        )
        redacted = redactor.call(messages: messages)
        if payload.key?(:messages)
          payload.merge(messages: redacted, privacy_redacted: true)
        else
          payload.merge("messages" => redacted, "privacy_redacted" => true)
        end
      rescue StandardError
        payload
      end

      def default_store
        @default_store ||= PrivacyRuleStore.new(
          config_root: ENV.fetch("ATLAS_CONFIG_ROOT", Dir.pwd),
          db: resolve_db
        )
      end

      def reset_store!
        @default_store = nil
      end

      def configure_store!(store)
        @default_store = store
      end

      def resolve_db
        url = ENV["DATABASE_URL"].to_s
        return nil if url.empty?

        require "sequel"
        Sequel.connect(url)
      rescue StandardError
        nil
      end
      private_class_method :resolve_db
    end
  end
end
