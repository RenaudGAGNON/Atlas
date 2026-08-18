# frozen_string_literal: true

module Atlas
  module Workflow
    class WorkflowRun
      attr_reader :workflow_id, :team, :inputs, :blackboard, :step_runs, :status

      STATUSES = %i[pending running completed failed].freeze

      def initialize(workflow:, inputs: {}, blackboard: nil)
        @workflow_id = workflow.id
        @team = workflow.team
        @inputs = inputs.transform_keys(&:to_s)
        @blackboard = (blackboard || {}).transform_keys(&:to_s)
        @step_runs = workflow.steps.to_h { |step| [step.id, StepRun.new(step_id: step.id)] }
        @status = :pending
        @reject_counts = Hash.new(0)
      end

      def step_run(step_id)
        step_runs[step_id.to_s]
      end

      def completed?
        status == :completed
      end

      def failed?
        status == :failed
      end

      def waiting_human?
        step_runs.values.any?(&:waiting_human?)
      end

      def mark_running!
        @status = :running
      end

      def mark_completed!
        @status = :completed
      end

      def mark_failed!
        @status = :failed
      end

      def write_blackboard(section:, key:, value:)
        section = section.to_s
        key = key.to_s
        @blackboard[section] ||= {}
        @blackboard[section][key] = value
      end

      def reject_count(step_id)
        @reject_counts[step_id.to_s]
      end

      def increment_reject_count!(step_id)
        @reject_counts[step_id.to_s] += 1
      end
    end
  end
end
