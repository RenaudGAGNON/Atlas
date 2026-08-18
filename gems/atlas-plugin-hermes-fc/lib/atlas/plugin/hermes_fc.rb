# frozen_string_literal: true

require "json"
require "atlas/plugins"

module Atlas
  module Plugin
    module HermesFc
      module FormatTools
        module_function

        def call(payload)
          tools = payload[:tools] || payload["tools"] || []
          xml = "<tools>\n#{tools.map { |t| tool_xml(t) }.join("\n")}\n</tools>"
          payload.merge(formatted_tools: xml)
        end

        def tool_xml(tool)
          fn = tool[:function] || tool["function"] || tool
          name = fn[:name] || fn["name"]
          desc = fn[:description] || fn["description"] || ""
          params = fn[:parameters] || fn["parameters"] || {}
          "<tool name=\"#{name}\"><description>#{desc}</description>" \
            "<parameters>#{JSON.generate(params)}</parameters></tool>"
        end
      end

      module ParseToolCalls
        TOOL_CALL_PATTERN = %r{<tool_call>\s*<name>([^<]+)</name>\s*<arguments>(.*?)</arguments>\s*</tool_call>}m

        module_function

        def call(payload)
          content = payload[:content] || payload["content"] || ""
          calls = content.scan(TOOL_CALL_PATTERN).map.with_index do |(name, args), index|
            {
              id: "call_#{index}",
              name: name.strip,
              arguments: args.strip
            }
          end
          payload.merge(tool_calls: calls)
        end
      end
    end
  end
end

Atlas::Plugin.register :hermes_fc do |ctx|
  ctx.hooks :format_tools_for_prompt, Atlas::Plugin::HermesFc::FormatTools
  ctx.hooks :parse_tool_calls, Atlas::Plugin::HermesFc::ParseToolCalls
end
