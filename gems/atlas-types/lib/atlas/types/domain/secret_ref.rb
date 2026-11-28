# frozen_string_literal: true

require "securerandom"

module Atlas
  module Types
    # Opaque credential handle — never serialize the secret into LLM context.
    class SecretRef
      attr_reader :scope, :handle, :broker

      def self.placeholder(scope)
        "{{secret:#{scope}}}"
      end

      def self.parse_placeholder(text)
        return nil unless text.to_s =~ /\A\{\{secret:([^}]+)\}\}\z/

        new(scope: Regexp.last_match(1), handle: nil, broker: :unresolved)
      end

      def initialize(scope:, handle: nil, broker: :env)
        @scope = scope.to_s
        @handle = handle || "sr_#{SecureRandom.hex(8)}"
        @broker = broker.to_sym
      end

      def to_s
        self.class.placeholder(scope)
      end

      def inspect
        "#<Atlas::Types::SecretRef scope=#{scope} handle=#{handle} broker=#{broker}>"
      end

      def to_h
        { "scope" => scope, "handle" => handle, "broker" => broker.to_s, "opaque" => true }
      end

      def secret_value?
        false
      end
    end
  end
end
