# frozen_string_literal: true

require "json"
require "timeout"

module Atlas
  module Router
    class LlmTaskClassifier
      TIMEOUT = 5

      def initialize(complete:, model:, timeout: TIMEOUT)
        @complete = complete
        @model = model
        @timeout = timeout
      end

      def call(task:, labels:)
        result = Timeout.timeout(@timeout) do
          @complete.call(messages: classify_messages(task, labels), model: @model)
        end
        parse(extract_content(result), labels)
      rescue StandardError
        nil
      end

      private

      def classify_messages(task, labels)
        roles = Array(labels[:task_roles] || labels["task_roles"]).join(", ")
        types = Array(labels[:task_types] || labels["task_types"]).join(", ")
        [
          {
            role: :system,
            content: "Classify the task. Roles: #{roles}. Types: #{types}. " \
                     "Reply with JSON only: {\"task_role\":\"...\"} or {\"task_type\":\"...\"}."
          },
          { role: :user, content: task.inspect }
        ]
      end

      def extract_content(result)
        return result if result.is_a?(String)
        return result[:content].to_s if result.is_a?(Hash) && result.key?(:content)
        return result["content"].to_s if result.is_a?(Hash) && result.key?("content")
        return result.content.to_s if result.respond_to?(:content)

        result.to_s
      end

      def parse(content, labels)
        json = JSON.parse(content.to_s[/\{.*\}/m].to_s)
        picked = {
          task_role: pick_label(json["task_role"] || json[:task_role], labels, :task_roles),
          task_type: pick_label(json["task_type"] || json[:task_type], labels, :task_types)
        }.compact
        picked.empty? ? nil : picked
      rescue JSON::ParserError
        nil
      end

      def pick_label(value, labels, key)
        return nil if value.nil?

        allowed = Array(labels[key] || labels[key.to_s]).map(&:to_s)
        return value.to_s if allowed.empty? || allowed.include?(value.to_s)

        nil
      end
    end
  end
end
