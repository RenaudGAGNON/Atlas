# frozen_string_literal: true

module Atlas
  module Workflow
    class StepRun
      attr_reader :step_id, :status, :attempt, :output, :error, :started_at, :finished_at

      def initialize(step_id:, status: StepStatus::PENDING, attempt: 0, output: nil, error: nil)
        @step_id = step_id.to_s
        @status = StepStatus.coerce(status)
        @attempt = attempt
        @output = output
        @error = error
        @started_at = nil
        @finished_at = nil
      end

      def pending?
        status == StepStatus::PENDING
      end

      def running?
        status == StepStatus::RUNNING
      end

      def done?
        status == StepStatus::DONE
      end

      def failed?
        status == StepStatus::FAILED
      end

      def skipped?
        status == StepStatus::SKIPPED
      end

      def waiting_human?
        status == StepStatus::WAITING_HUMAN
      end

      def terminal?
        StepStatus.terminal?(status)
      end

      def mark_running!
        @status = StepStatus::RUNNING
        @started_at ||= Time.now.utc
        self
      end

      def mark_done!(output: nil)
        @status = StepStatus::DONE
        @output = output
        @error = nil
        @finished_at = Time.now.utc
        self
      end

      def mark_failed!(error:)
        @status = StepStatus::FAILED
        @error = error
        @finished_at = Time.now.utc
        self
      end

      def mark_skipped!(reason: nil)
        @status = StepStatus::SKIPPED
        @output = { reason: reason }
        @finished_at = Time.now.utc
        self
      end

      def mark_waiting_human!(output: nil)
        @status = StepStatus::WAITING_HUMAN
        @output = output unless output.nil?
        self
      end

      def reset_for_retry!
        @status = StepStatus::PENDING
        @attempt += 1
        @error = nil
        @finished_at = nil
        self
      end
    end
  end
end
