# frozen_string_literal: true

module Atlas
  module Gateway
    module JsonLineProtocol
      module_function

      def encode(message)
        payload = message.is_a?(ProtocolMessage) ? message.to_h : message
        JSON.generate(payload)
      end

      def decode(line)
        return nil if line.nil? || line.strip.empty?

        hash = JSON.parse(line, symbolize_names: true)
        ProtocolMessage.from_h(hash)
      rescue JSON::ParserError => e
        raise Atlas::Gateway::Error, "invalid protocol line: #{e.message}"
      end
    end
  end
end

require "json"
