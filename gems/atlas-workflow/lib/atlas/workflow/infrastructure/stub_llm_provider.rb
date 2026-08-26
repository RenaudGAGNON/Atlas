# frozen_string_literal: true

module Atlas
  module Workflow
    class StubLlmProvider
      include Atlas::Ports::LlmProvider

      attr_accessor :responses

      def initialize(responses: {})
        @responses = responses
        @default_response = { status: :approved, content: "stub agent output" }
      end

      # Port signature uses model/tools/stream; stub ignores them.
      def complete(messages:, model:, tools: [], stream: false, &on_delta)
        role = extract_role(messages)
        response = @responses.fetch(role, @default_response)
        response = response.call if response.is_a?(Proc)
        content = response.is_a?(Hash) ? response[:content].to_s : response.to_s
        on_delta&.call({ type: :content, text: content }) if stream && on_delta
        response.is_a?(Hash) ? response : { content: content, tool_calls: [] }
      end

      def register(role, response = nil, &block)
        @responses[role.to_s] = block || response
      end

      private

      def extract_role(messages)
        system = messages.find { |m| m[:role] == :system || m["role"] == "system" }
        return "default" unless system

        content = system[:content] || system["content"]
        content.to_s[/role:\s*(\w+)/, 1] || "default"
      end
    end
  end
end
