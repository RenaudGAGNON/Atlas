# frozen_string_literal: true

require "thor"
require "json"

module Atlas
  module CLI
    module Commands
      class Export < Thor
        package_name "atlas export"

        def self.exit_on_failure?
          true
        end

        desc "trajectories", "Export a mission trajectory as JSONL (no training)"
        option :mission, type: :string, required: true, aliases: "-m", desc: "Mission ID"
        option :profile, aliases: "-p", type: :string, desc: "Profile name"
        def trajectories
          require "atlas/eval"

          profile = options[:profile] || Profile.name
          ENV["ATLAS_PROFILE"] = profile
          db = Database.connect(profile: profile)
          mission_id = options[:mission]
          status = Atlas::Mission::GetMissionStatus.new(db).call(mission_id: mission_id)
          abort(status.failure.message) if status.failure?

          payload = status.value!
          mission = payload[:mission]
          artifacts = flatten_blackboard(payload[:blackboard])
          report = Atlas::Eval::EvaluateMission.new.call(mission: mission, artifacts: artifacts)
          scores = report.success? ? report.value!.to_h : nil
          path = Atlas::Eval::ExportTrajectory.from_mission(mission, scores: scores)
          puts path
        end

        desc "atropos", "Export mission trajectory in Atropos-compatible JSONL (export only, no GPU training)"
        option :mission, type: :string, required: true, aliases: "-m", desc: "Mission ID"
        option :output, type: :string, required: true, aliases: "-o", desc: "Output JSONL path"
        option :min_score, type: :numeric, default: nil, desc: "Minimum weighted_total score to include"
        option :profile, aliases: "-p", type: :string, desc: "Profile name"
        def atropos
          require "atlas/eval"

          profile = options[:profile] || Profile.name
          ENV["ATLAS_PROFILE"] = profile
          db = Database.connect(profile: profile)
          mission_id = options[:mission]
          status = Atlas::Mission::GetMissionStatus.new(db).call(mission_id: mission_id)
          abort(status.failure.message) if status.failure?

          payload = status.value!
          mission = payload[:mission]
          artifacts = flatten_blackboard(payload[:blackboard])
          report = Atlas::Eval::EvaluateMission.new.call(mission: mission, artifacts: artifacts)
          scores = report.success? ? report.value!.to_h : nil
          result = Atlas::Eval::ExportAtroposDataset.from_mission(
            mission,
            scores: scores,
            output_path: options[:output],
            min_score: options[:min_score]
          )
          abort(result.failure.message) if result.failure?

          export = result.value!
          puts JSON.generate(
            output_path: export.output_path,
            trajectory_id: export.trajectory_id,
            reward: export.reward,
            included: export.included
          )
        end

        desc "session-log", "Export session log trajectory JSONL (EPIC-45)"
        option :session, type: :string, required: true, aliases: "-s", desc: "Session ID"
        option :source, type: :string, desc: "Optional source filter"
        option :profile, aliases: "-p", type: :string, desc: "Profile name"
        def session_log
          require "atlas/eval"
          require "atlas/runtime"

          profile = options[:profile] || Profile.name
          ENV["ATLAS_PROFILE"] = profile
          db = Database.connect(profile: profile)
          unless db.table_exists?(:runtime_events)
            abort("runtime_events table missing")
          end

          store = Atlas::Runtime::SequelEventStore.new(db)
          path = Atlas::Eval::ExportTrajectory.from_session_log(
            session_id: options[:session],
            event_store: store,
            source: options[:source]
          )
          puts path
        end

        no_commands do
          def flatten_blackboard(snapshot)
            snapshot.to_h.transform_values do |entries|
              next entries unless entries.is_a?(Hash)

              entries.transform_values do |meta|
                meta.is_a?(Hash) && meta.key?("value") ? meta["value"] : meta
              end
            end
          end
        end
      end
    end
  end
end
