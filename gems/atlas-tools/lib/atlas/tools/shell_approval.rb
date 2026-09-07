# frozen_string_literal: true

require "digest/sha2"

module Atlas
  module Tools
    module ShellApproval
      class AutoApprove
        def approve?(command:, context: {})
          true
        end
      end

      class Callback
        def initialize(&block)
          @callback = block
        end

        def approve?(command:, context: {})
          @callback.call(command: command, context: context)
        end
      end

      class DenyAll
        def approve?(_command: nil, **)
          false
        end
      end

      # Bridges PolicyGate `require_approval` to DurableHumanApproval (Operator UI / CLI).
      # No silent auto-approve: creates a pending request and returns false until resolved.
      class Durable
        attr_reader :last_request_id

        def initialize(human_approval)
          @human_approval = human_approval
          @last_request_id = nil
        end

        def approve?(command:, context: {})
          digest = digest_for(command: command, context: context)
          if @human_approval.approved?(action_digest: digest)
            @last_request_id = @human_approval.latest_id(action_digest: digest, status: "approved")
            return true
          end

          pending_id = @human_approval.latest_id(action_digest: digest, status: "pending")
          if pending_id
            @last_request_id = pending_id
            return false
          end

          result = @human_approval.request(
            action: command.to_s,
            context: stringify_context(context).merge(
              "action_digest" => digest,
              "command" => command.to_s
            )
          )
          @last_request_id = result[:request_id] || result["request_id"]
          false
        end

        private

        def digest_for(command:, context:)
          explicit = context[:digest] || context[:action_digest] || context["digest"] || context["action_digest"]
          return explicit.to_s unless explicit.to_s.empty?

          Digest::SHA256.hexdigest(command.to_s)
        end

        def stringify_context(context)
          context.to_h.transform_keys(&:to_s).transform_values do |v|
            case v
            when Hash then v.transform_keys(&:to_s)
            else v
            end
          end
        rescue StandardError
          { "raw" => context.inspect }
        end
      end
    end
  end
end
