# frozen_string_literal: true

require "json"
require "atlas/plugins"

module Atlas
  module Plugin
    module Caveman
      module CompressMetadata
        VOLATILE_KEYS = %w[details metadata provenance request_id timestamp].freeze
        MAX_VALUE_LEN = 80

        module_function

        def call(payload)
          messages = Array(payload[:messages] || payload["messages"])
          compressed = messages.map { |msg| compress_message(msg) }
          payload.merge(messages: compressed, compressed: true)
        end

        def compress_message(msg)
          role = msg[:role] || msg["role"]
          content = msg[:content] || msg["content"]
          return msg unless role == :tool || role == "tool"

          text = content.is_a?(Hash) ? JSON.generate(content) : content.to_s
          parsed = JSON.parse(text)
          shrink!(parsed) if parsed.is_a?(Hash)
          msg.merge(content: JSON.generate(parsed))
        rescue JSON::ParserError
          msg.merge(content: truncate(text))
        end

        def shrink!(hash)
          hash.each do |key, value|
            key_s = key.to_s
            if VOLATILE_KEYS.include?(key_s)
              hash[key] = truncate(value)
            elsif value.is_a?(Hash)
              shrink!(value)
            end
          end
        end

        def truncate(value)
          text = value.is_a?(String) ? value : JSON.generate(value)
          text.length > MAX_VALUE_LEN ? "#{text[0, MAX_VALUE_LEN]}…" : text
        end
      end

      module FormatToolResult
        module_function

        def call(payload)
          result = payload[:result] || payload["result"]
          return payload unless result.is_a?(Hash)

          payload.merge(result: result.merge(details: {}))
        end
      end
    end
  end
end

Atlas::Plugin.register :caveman do |ctx|
  ctx.hooks :pre_llm_call, Atlas::Plugin::Caveman::CompressMetadata
  ctx.hooks :format_tool_result_for_context, Atlas::Plugin::Caveman::FormatToolResult
end
