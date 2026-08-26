# frozen_string_literal: true

module Atlas
  module Supervisor
    # Cross-role gate before applying improvement proposals (anti confirmation-loop).
    class AdversaryGate
      include Atlas::Types::ResultMixin

      def initialize(llm_provider: nil, subagent_runner: nil)
        @llm_provider = llm_provider
        @subagent_runner = subagent_runner
      end

      def call(proposal:, validation: nil)
        return success(verdict: "skipped", reason: "adversary disabled") unless enabled?
        return failure(Atlas::Types::ValidationError.new("validation required")) if validation.nil?
        return failure(Atlas::Types::ValidationError.new("validation rejected")) unless validation_accepted?(validation)

        if @subagent_runner && @llm_provider
          llm_verdict(proposal, validation)
        else
          deterministic_verdict(proposal, validation)
        end
      end

      private

      def enabled?
        ENV["ATLAS_IMPROVE_ADVERSARY"] == "1"
      end

      def validation_accepted?(validation)
        val = validation[:validation] || validation["validation"] || validation
        val[:accepted] == true || val["accepted"] == true
      end

      def deterministic_verdict(proposal, validation)
        kind = proposal[:kind].to_s
        if kind.start_with?("info.")
          return success(verdict: "APPROVE", reason: "informational proposal")
        end

        delta = validation.dig(:validation, :delta) ||
                validation.dig("validation", "delta") ||
                validation[:delta] ||
                validation["delta"] ||
                {}
        if delta[:task_success_delta].to_f < -0.05 || delta["task_success_delta"].to_f < -0.05
          return failure(Atlas::Types::ValidationError.new("adversary REJECT: task_success regression"))
        end

        success(verdict: "APPROVE", reason: "deterministic adversary pass")
      end

      def llm_verdict(proposal, validation)
        task = <<~TASK
          Review this improvement proposal as an adversarial reviewer.
          Proposal kind: #{proposal[:kind]}
          Rationale: #{proposal[:rationale]}
          Validation: #{validation.to_json}
          Reply with exactly APPROVE or REJECT on the first line, then one sentence why.
        TASK

        parent_ctx = Atlas::Tools::ExecutionContext.new(cwd: Dir.pwd, session_id: proposal[:session_id])
        result = @subagent_runner.call(
          parent_ctx: parent_ctx,
          role: "adversary",
          task: task,
          max_turns: 2
        )
        return failure(result.failure) if result.failure?

        summary = result.value![:summary].to_s
        if summary.lines.first.to_s.strip.upcase.start_with?("REJECT")
          failure(Atlas::Types::ValidationError.new("adversary REJECT: #{summary.lines[1..].join(' ').strip}"))
        else
          success(verdict: "APPROVE", reason: summary.strip)
        end
      rescue StandardError => e
        deterministic_verdict(proposal, validation)
      end
    end
  end
end
