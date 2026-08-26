# frozen_string_literal: true

require "thor"

module Atlas
  module CLI
    module Commands
      class Mcp < Thor
        desc "list", "List configured MCP servers and discovered tools"
        def list
          require "atlas/mcp"

          host = Atlas::Mcp::Host.new
          rows = host.list
          if rows.empty?
            puts "No MCP servers in config/mcp.yml"
          else
            rows.each do |row|
              if row[:error]
                puts "#{row[:name]} error=#{row[:error]}"
              else
                tools = Array(row[:tools]).join(", ")
                resources = Array(row[:resources]).join(", ")
                prompts = Array(row[:prompts]).join(", ")
                puts "#{row[:name]} tools=[#{tools}] resources=[#{resources}] prompts=[#{prompts}]"
              end
            end
          end
        ensure
          host&.close
        end

        desc "serve", "Expose Atlas tools as MCP server over stdio"
        option :whitelist, type: :array, default: %w[read_file grep memory echo todo skill],
                          desc: "Tools to expose"
        def serve
          require "atlas/mcp"

          registry = Atlas::Tools::Boot.default_registry
          server = Atlas::Mcp::StdioServer.new(registry: registry, whitelist: options[:whitelist])
          server.run
        end
      end
    end
  end
end
