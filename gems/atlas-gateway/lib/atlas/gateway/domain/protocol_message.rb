# frozen_string_literal: true

module Atlas
  module Gateway
    class ProtocolMessage
      INBOUND_TYPES = %w[ready message_received slash_command worker_error worker_exit mission_notify thread_created thread_error].freeze
      OUTBOUND_TYPES = %w[send_message edit_message reply shutdown ping start_thread].freeze

      attr_reader :type, :payload

      def initialize(type:, payload: {})
        @type = type.to_s
        @payload = payload.transform_keys(&:to_sym)
      end

      def to_h
        { type: type, **payload.transform_keys(&:to_s) }
      end

      def to_json(*)
        to_h.to_json(*)
      end

      def self.from_h(hash)
        data = hash.transform_keys(&:to_sym)
        type = data.delete(:type)
        new(type: type, payload: data)
      end

      def inbound?
        INBOUND_TYPES.include?(type)
      end

      def outbound?
        OUTBOUND_TYPES.include?(type)
      end
    end
  end
end
