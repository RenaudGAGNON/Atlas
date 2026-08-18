# frozen_string_literal: true

module Atlas
  module Mission
    class StepRun
      attr_reader :id, :mission_id, :step_id, :step_type, :status, :attempt, :depends_on, :payload

      TaskNode = self

      def initialize(
        mission_id:,
        step_id:,
        step_type:,
        status: StepRunStatus::PENDING,
        attempt: 0,
        depends_on: [],
        payload: {},
        id: nil
      )
        @id = id
        @mission_id = mission_id.is_a?(Atlas::Types::MissionId) ? mission_id : Atlas::Types::MissionId.new(mission_id)
        @step_id = step_id.to_s
        @step_type = step_type.to_s
        @status = StepRunStatus.coerce(status)
        @attempt = attempt.to_i
        @depends_on = Array(depends_on).map(&:to_s)
        @payload = normalize_payload(payload)
      end

      def pending?
        status == StepRunStatus::PENDING
      end

      def running?
        status == StepRunStatus::RUNNING
      end

      def done?
        status == StepRunStatus::DONE
      end

      def failed?
        status == StepRunStatus::FAILED
      end

      def terminal?
        StepRunStatus.terminal?(status)
      end

      def advance!
        raise Atlas::Types::ValidationError, "step #{step_id} is not pending" unless pending?

        @status = StepRunStatus::RUNNING
        self
      end

      def complete!(output: nil)
        raise Atlas::Types::ValidationError, "step #{step_id} is not running" unless running?

        @status = StepRunStatus::DONE
        @payload = payload.merge("output" => output)
        self
      end

      def fail!(error:)
        @status = StepRunStatus::FAILED
        @payload = payload.merge("error" => error)
        self
      end

      def skip!(reason: nil)
        @status = StepRunStatus::SKIPPED
        @payload = payload.merge("skip_reason" => reason)
        self
      end

      def to_h
        {
          id: id,
          mission_id: mission_id.to_s,
          step_id: step_id,
          step_type: step_type,
          status: status.to_s,
          attempt: attempt,
          depends_on: depends_on,
          payload: payload
        }
      end

      private

      def normalize_payload(value)
        case value
        when Hash
          value.transform_keys(&:to_s)
        when String
          JSON.parse(value)
        else
          {}
        end
      end
    end
  end
end
