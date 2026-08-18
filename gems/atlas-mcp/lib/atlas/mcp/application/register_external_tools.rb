# frozen_string_literal: true

require "json"

module Atlas
  module Mcp
    class RegisterExternalTools
      def initialize(registry:, client:)
        @registry = registry
        @client = client
      end

      def call(tools)
        Array(tools).each { |tool| register(tool) }
        @registry
      end

      def self.extract_text(result)
        payload = result.is_a?(Hash) ? result : {}
        content = payload["content"] || payload[:content]
        return JSON.generate(payload) unless content.is_a?(Array)

        content.filter_map { |part| part["text"] || part[:text] }.join("\n")
      end

      private

      def register(tool)
        @registry.register(tool_name(tool), build_definition(tool))
      end

      def tool_name(tool)
        (tool[:name] || tool["name"]).to_s
      end

      def build_definition(tool)
        name = tool_name(tool)
        description_text = (tool[:description] || tool["description"]).to_s
        properties, required_keys = schema_fields(tool)
        client = @client

        Atlas::Tools::Definition.build(name) do
          description description_text
          capability "mcp:external"
          params do
            properties.each_key do |key|
              if required_keys.include?(key.to_s)
                required(key.to_sym).filled(:string)
              else
                optional(key.to_sym).maybe(:string)
              end
            end
          end
          execute do |**args|
            args.delete(:ctx)
            result = client.call_tool(name: name, arguments: args)
            text = RegisterExternalTools.extract_text(result)
            Atlas::Response.text(text, details: { mcp: true, tool: name })
          end
        end
      end

      def schema_fields(tool)
        schema = tool[:inputSchema] || tool["inputSchema"] || {}
        properties = schema[:properties] || schema["properties"] || {}
        required_keys = Array(schema[:required] || schema["required"]).map(&:to_s)
        [properties, required_keys]
      end
    end
  end
end
