# frozen_string_literal: true

module Atlas
  module Mission
    class MissionRepository
      def initialize(db)
        @db = db
      end

      def save!(mission)
        now = Time.now.utc
        row = {
          id: mission.id.to_s,
          team_id: mission.team_id,
          workflow_id: mission.workflow_id,
          objective: mission.objective,
          status: mission.status.to_s,
          constraints: encode_json(mission.constraints),
          inputs: encode_json(mission.inputs),
          created_at: mission.created_at || now,
          updated_at: now
        }

        if @db[:missions][id: mission.id.to_s]
          @db[:missions].where(id: mission.id.to_s).update(row.except(:created_at))
        else
          @db[:missions].insert(row)
        end

        persist_step_runs!(mission)
        mission
      end

      def find(mission_id)
        row = @db[:missions][id: mission_id.to_s]
        return nil unless row

        build_mission(row)
      end

      def list(limit: 100)
        @db[:missions]
          .order(Sequel.desc(:updated_at))
          .limit(limit)
          .map { |row| build_mission(row) }
      end

      def update_status!(mission_id, status)
        @db[:missions].where(id: mission_id.to_s).update(
          status: status.to_s,
          updated_at: Time.now.utc
        )
      end

      private

      def persist_step_runs!(mission)
        mission.step_runs.each do |step_run|
          row = {
            mission_id: mission.id.to_s,
            step_id: step_run.step_id,
            step_type: step_run.step_type,
            status: step_run.status.to_s,
            attempt: step_run.attempt,
            depends_on: encode_json(step_run.depends_on),
            payload: encode_json(step_run.payload)
          }

          existing = @db[:step_runs][mission_id: mission.id.to_s, step_id: step_run.step_id]
          if existing
            @db[:step_runs].where(id: existing[:id]).update(row)
          else
            @db[:step_runs].insert(row)
          end
        end
      end

      def build_mission(row)
        step_rows = @db[:step_runs].where(mission_id: row[:id]).all
        step_runs = step_rows.map { |sr| build_step_run(row[:id], sr) }

        Mission.new(
          id: row[:id],
          team_id: row[:team_id],
          workflow_id: row[:workflow_id],
          objective: row[:objective],
          status: row[:status],
          constraints: decode_json(row[:constraints]),
          inputs: decode_json(row[:inputs]),
          created_at: row[:created_at],
          updated_at: row[:updated_at],
          step_runs: step_runs
        )
      end

      def build_step_run(mission_id, row)
        StepRun.new(
          id: row[:id],
          mission_id: mission_id,
          step_id: row[:step_id],
          step_type: row[:step_type],
          status: row[:status],
          attempt: row[:attempt],
          depends_on: decode_json(row[:depends_on]),
          payload: decode_json(row[:payload])
        )
      end

      def encode_json(value)
        if @db.database_type == :postgres
          Sequel.pg_jsonb(value)
        else
          value.to_json
        end
      end

      def decode_json(value)
        case value
        when String
          JSON.parse(value)
        when Hash
          value.transform_keys(&:to_s)
        else
          value || {}
        end
      end
    end
  end
end
