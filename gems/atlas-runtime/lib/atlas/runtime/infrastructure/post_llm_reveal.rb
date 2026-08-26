# frozen_string_literal: true

module Atlas
  module Runtime
    # Restore profile name tokens in LLM output for operators (UI / Discord / CLI).
    module PostLlmReveal
      module_function

      def call(payload, store: nil)
        store ||= default_store
        return payload unless store&.enabled?

        revealer = revealer_for(store)
        return payload if revealer.nil?

        if payload.is_a?(Hash)
          reveal_payload(payload, revealer)
        else
          revealer.reveal_text(payload.to_s)
        end
      rescue StandardError
        payload
      end

      def reveal_text(text, store: nil)
        store ||= default_store
        return text.to_s unless store&.enabled?

        revealer = revealer_for(store)
        return text.to_s if revealer.nil?

        revealer.reveal_text(text)
      rescue StandardError
        text.to_s
      end

      def revealer_for(store)
        map = store.respond_to?(:reveal_map) ? store.reveal_map : {}
        return nil if map.nil? || map.empty?

        RevealMessages.new(reveal_map: map)
      end
      private_class_method :revealer_for

      def reveal_payload(payload, revealer)
        content = payload[:content] || payload["content"]
        return payload if content.nil?

        revealed = revealer.reveal_text(content)
        if payload.key?(:content)
          payload.merge(content: revealed, privacy_revealed: true)
        else
          payload.merge("content" => revealed, "privacy_revealed" => true)
        end
      end
      private_class_method :reveal_payload

      def default_store
        return PreLlmRedaction.default_store if defined?(PreLlmRedaction)

        nil
      end
      private_class_method :default_store
    end
  end
end
