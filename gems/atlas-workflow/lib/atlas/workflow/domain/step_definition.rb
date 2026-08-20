# frozen_string_literal: true

module Atlas
  module Workflow
    class StepDefinition
      attr_reader :id, :type, :depends_on, :handler, :role, :inputs, :outputs,
                  :retry_policy, :timeout, :on_failure, :on_reject, :when_expr, :always,
                  :prompt, :arms, :wait

      def initialize(
        id:,
        type:,
        depends_on: [],
        handler: nil,
        role: nil,
        inputs: [],
        outputs: nil,
        retry_policy: nil,
        timeout: nil,
        on_failure: nil,
        on_reject: nil,
        when: nil,
        always: false,
        prompt: nil,
        arms: [],
        wait: nil
      )
        @id = id.to_s
        @type = StepType.coerce(type)
        @depends_on = Array(depends_on).map(&:to_s)
        @handler = handler&.to_s
        @role = role&.to_s
        @inputs = Array(inputs).map(&:to_s)
        @outputs = normalize_outputs(outputs)
        @retry_policy = normalize_retry(retry_policy)
        @timeout = timeout
        @on_failure = normalize_edge(on_failure)
        @on_reject = normalize_on_reject(on_reject)
        @when_expr = binding.local_variable_get(:when)
        @always = always == true
        @prompt = prompt&.to_s
        @arms = Array(arms).map(&:to_s)
        @wait = wait&.to_s

        validate!
        freeze
      end

      def tool?
        type == StepType::TOOL
      end

      def agent?
        type == StepType::AGENT
      end

      def human?
        type == StepType::HUMAN
      end

      def condition?
        type == StepType::CONDITION
      end

      def parallel?
        type == StepType::PARALLEL
      end

      private

      def normalize_outputs(value)
        return {} if value.nil?

        value.transform_keys(&:to_s).transform_values(&:to_s)
      end

      def normalize_retry(value)
        return { max: 0, delay: 0 } if value.nil?

        if value.is_a?(Integer)
          { max: value, delay: 0 }
        else
          value.transform_keys(&:to_sym)
        end
      end

      def normalize_edge(value)
        return nil if value.nil?

        value.transform_keys(&:to_sym)
      end

      def normalize_on_reject(value)
        return nil if value.nil?

        value.transform_keys(&:to_sym).tap do |cfg|
          cfg[:retry] = cfg[:retry].to_s if cfg[:retry]
          cfg[:max] = cfg[:max].to_i if cfg.key?(:max)
        end
      end

      def validate!
        raise Atlas::Types::ValidationError, "step id cannot be blank" if id.empty?
        raise Atlas::Types::ValidationError, "tool step #{id} requires handler" if tool? && handler.nil?
        raise Atlas::Types::ValidationError, "agent step #{id} requires role" if agent? && role.nil?
        if condition? && handler.nil? && when_expr.nil?
          raise Atlas::Types::ValidationError,
                "condition step #{id} requires handler or when"
        end
        raise Atlas::Types::ValidationError, "parallel step #{id} requires arms" if parallel? && arms.empty?
      end
    end
  end
end
