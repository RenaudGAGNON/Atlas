# frozen_string_literal: true

require "json"

module Atlas
  module Mcp
    class RegisterMcpSurface
      def initialize(registry:, host:)
        @registry = registry
        @host = host
      end

      def call
        register_resource_tool
        register_prompt_tool
        @registry
      end

      private

      def register_resource_tool
        host = @host
        @registry.register("mcp.resource", Atlas::Tools::Definition.build("mcp.resource") do
          description "List or read MCP resources over stdio"
          capability "mcp:external"
          params do
            optional(:action).maybe(:string)
            optional(:uri).maybe(:string)
            optional(:server).maybe(:string)
          end
          execute do |**args|
            args.delete(:ctx)
            action = (args[:action] || args["action"] || "list").to_s
            payload = case action
                      when "read"
                        host.read_resource(uri: (args[:uri] || args["uri"]).to_s, server: args[:server] || args["server"])
                      else
                        host.resources(server: args[:server] || args["server"])
                      end
            Atlas::Response.text(JSON.generate(payload), details: { mcp: true, surface: "resource" })
          end
        end)
      end

      def register_prompt_tool
        host = @host
        @registry.register("mcp.prompt", Atlas::Tools::Definition.build("mcp.prompt") do
          description "List or get MCP prompts over stdio"
          capability "mcp:external"
          params do
            optional(:action).maybe(:string)
            optional(:name).maybe(:string)
            optional(:server).maybe(:string)
          end
          execute do |**args|
            args.delete(:ctx)
            action = (args[:action] || args["action"] || "list").to_s
            payload = case action
                      when "get"
                        host.get_prompt(name: (args[:name] || args["name"]).to_s, server: args[:server] || args["server"])
                      else
                        host.prompts(server: args[:server] || args["server"])
                      end
            Atlas::Response.text(JSON.generate(payload), details: { mcp: true, surface: "prompt" })
          end
        end)
      end
    end
  end
end
