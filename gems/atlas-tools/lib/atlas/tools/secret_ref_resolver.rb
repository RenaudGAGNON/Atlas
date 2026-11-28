# frozen_string_literal: true

module Atlas
  module Tools
    # Resolves {{secret:scope}} placeholders / SecretRef values before tool execution.
    class SecretRefResolver
      PLACEHOLDER = /\A\{\{secret:([^}]+)\}\}\z/

      def initialize(broker:, agent_id: nil, session_id: nil, audit: nil)
        @broker = broker
        @agent_id = agent_id
        @session_id = session_id
        @audit = audit
      end

      def resolve_params(params)
        walk(params)
      end

      private

      def walk(value)
        case value
        when Hash
          value.transform_values { |v| walk(v) }
        when Array
          value.map { |v| walk(v) }
        when Atlas::Types::SecretRef
          resolve_ref(value)
        when String
          if (m = value.match(PLACEHOLDER))
            resolve_scope(m[1])
          else
            value
          end
        else
          value
        end
      end

      def resolve_ref(ref)
        resolve_scope(ref.scope, handle: ref.handle, broker_name: ref.broker)
      end

      def resolve_scope(scope, handle: nil, broker_name: nil)
        return "{{secret:#{scope}}}" unless @broker

        digest = Digest::SHA256.hexdigest("#{@agent_id}:#{@session_id}:#{scope}")
        result = @broker.mint(scope: scope, action_digest: digest, agent_id: @agent_id)
        @audit&.call(scope: scope, ok: result[:ok], agent_id: @agent_id, session_id: @session_id)
        return "{{secret:#{scope}}}" unless result[:ok]

        # Never return the raw secret into params that may reach the LLM again.
        # Replace with opaque SecretRef handle for host-side proxy use.
        handle_obj = result[:handle] || result[:secret_ref]
        if handle_obj.is_a?(Atlas::Types::SecretRef)
          handle_obj
        elsif handle_obj.respond_to?(:id)
          Atlas::Types::SecretRef.new(scope: scope, handle: handle_obj.id, broker: broker_name || :env)
        else
          Atlas::Types::SecretRef.new(scope: scope, handle: handle, broker: broker_name || :env)
        end
      end
    end
  end
end

require "digest/sha2"
