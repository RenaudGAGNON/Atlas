# frozen_string_literal: true

require "thor"

module Atlas
  module CLI
    module Commands
      module InputParser
        module_function

        def parse_key_values(pairs)
          Array(pairs).each_with_object({}) do |pair, acc|
            key, value = pair.to_s.split("=", 2)
            raise Thor::Error, "invalid --input #{pair.inspect}, expected key=value" unless key && value

            acc[key] = value
          end
        end

        def merge_sources(option_pairs:, env: ENV, inputs_file: nil)
          inputs = parse_key_values(option_pairs)
          inputs.merge!(load_file(inputs_file)) if inputs_file && !inputs_file.empty?
          env.each do |key, value|
            next unless key.start_with?("ATLAS_INPUT_")

            inputs[key.delete_prefix("ATLAS_INPUT_").downcase] = value
          end
          inputs
        end

        def load_file(path)
          require "yaml"
          ext = File.extname(path).downcase
          data = if ext == ".json"
                   JSON.parse(File.read(path))
                 else
                   YAML.safe_load_file(path, permitted_classes: [Symbol], aliases: true)
                 end
          case data
          when Hash then data.transform_keys(&:to_s)
          else
            raise Thor::Error, "inputs file must contain a mapping"
          end
        rescue Errno::ENOENT => e
          raise Thor::Error, e.message
        end
      end

      class Mission < Thor
        package_name "atlas mission"

        def self.exit_on_failure?
          true
        end

        desc "start FILE", "Start a BMAD mission from YAML"
        option :profile, aliases: "-p", type: :string, desc: "Profile name"
        def start(file)
          profile = options[:profile] || Profile.name
          ENV["ATLAS_PROFILE"] = profile
          db = Database.connect(profile: profile)
          result = Atlas::Mission::StartMission.new(db).call(path: file)

          abort(result.failure.message) if result.failure?

          mission = result.value!
          puts "Mission #{mission.id} started (#{mission.step_runs.size} steps)"
          mission.step_runs.each do |step|
            puts "  - #{step.step_id} (#{step.step_type}) #{step.status}"
          end
        end

        map "run" => :execute_mission

        desc "run [ID]", "Run or continue a BMAD mission via supervisor"
        option :file, type: :string, desc: "Mission YAML (starts new mission when ID omitted)"
        option :profile, aliases: "-p", type: :string
        def execute_mission(mission_id = nil)
          profile = options[:profile] || Profile.name
          ENV["ATLAS_PROFILE"] = profile
          db = Database.connect(profile: profile)
          queue = Atlas::Supervisor::MissionQueue.new(db)
          supervisor = Atlas::Supervisor::RunMission.new(db, on_complete: notify_proc, mission_queue: queue)
          result = if options[:file]
                     supervisor.call(mission_path: options[:file], mission_id: mission_id)
                   else
                     abort("Mission ID required without --file") unless mission_id

                     supervisor.call(mission_id: mission_id, continue: true)
                   end

          abort(result.failure.message) if result.failure?

          mission = result.value![:mission]
          puts "Mission #{mission.id} — #{mission.status}"
          mission.step_runs.each do |step|
            puts "  #{step.step_id}: #{step.status}"
          end
        end

        desc "status [ID]", "Show mission status"
        option :profile, aliases: "-p", type: :string
        def status(mission_id = nil)
          profile = options[:profile] || Profile.name
          db = Database.connect(profile: profile)
          id = mission_id || latest_mission_id(db)
          abort("No mission ID provided and none found") unless id

          result = Atlas::Mission::GetMissionStatus.new(db).call(mission_id: id)
          abort(result.failure.message) if result.failure?

          payload = result.value!
          mission = payload[:mission]
          puts "Mission #{mission.id} — #{mission.status}"
          payload[:step_summary].each do |step|
            puts "  #{step[:step_id]}: #{step[:status]} (attempt #{step[:attempt]})"
          end
        end

        desc "resume CHECKPOINT_ID", "Resume mission from checkpoint and continue execution"
        option :mission_id, type: :string, desc: "Mission ID (optional if checkpoint is unique)"
        option :workflow, type: :string, desc: "Workflow YAML path (for workflow-backed missions)"
        option :profile, aliases: "-p", type: :string
        def resume(checkpoint_id)
          profile = options[:profile] || Profile.name
          db = Database.connect(profile: profile)
          mission_id = options[:mission_id]
          unless mission_id
            checkpoint = Atlas::Mission::SequelCheckpointStore.new(db).load_by_id(checkpoint_id: checkpoint_id)
            abort("Checkpoint #{checkpoint_id} not found") unless checkpoint

            mission_id = checkpoint.mission_id
          end

          workflow = nil
          if options[:workflow]
            workflow = Atlas::Workflow::LoadWorkflow.new.call(options[:workflow])
            abort(workflow.failure.message) if workflow.failure?
            workflow = workflow.value!
          end

          result = Atlas::Mission::ResumeFromCheckpoint.new(db).call(
            mission_id: mission_id,
            checkpoint_id: checkpoint_id,
            workflow: workflow
          )
          abort(result.failure.message) if result.failure?

          mission = result.value![:mission]
          puts "Resumed mission #{mission.id} from checkpoint #{checkpoint_id}"

          if mission.workflow_backed?
            wf_path = options[:workflow] || workflow_path_for(db, mission)
            abort("Workflow path required for workflow-backed mission (--workflow)") unless wf_path

            exec = Atlas::Supervisor::RunWorkflow.new(db).call(
              workflow_path: wf_path,
              mission_id: mission.id,
              continue: true
            )
            abort(exec.failure.message) if exec.failure?

            finished = exec.value![:workflow_run]
            puts "Workflow continued — #{finished.status}"
            finished.step_runs.each do |step_id, step|
              puts "  #{step_id}: #{step.status}"
            end
          else
            exec = Atlas::Supervisor::RunMission.new(db).call(mission_id: mission.id, continue: true)
            abort(exec.failure.message) if exec.failure?

            puts "Mission continued — #{exec.value![:mission].status}"
          end
        end

        desc "blackboard [ID]", "Dump mission blackboard as YAML"
        option :profile, aliases: "-p", type: :string
        def blackboard(mission_id = nil)
          require "yaml"
          profile = options[:profile] || Profile.name
          db = Database.connect(profile: profile)
          id = mission_id || latest_mission_id(db)
          abort("No mission ID provided and none found") unless id

          result = Atlas::Mission::GetMissionStatus.new(db).call(mission_id: id)
          abort(result.failure.message) if result.failure?

          puts YAML.dump(result.value![:blackboard])
        end

        desc "approve ID", "Resume a workflow waiting on a human step"
        option :step, type: :string, required: true, desc: "Step id waiting for human approval"
        option :payload, type: :string, default: "{}", desc: "JSON payload returned to the workflow"
        option :workflow, type: :string, desc: "Workflow YAML path (for workflow-backed missions)"
        option :profile, aliases: "-p", type: :string
        def approve(mission_id)
          profile = options[:profile] || Profile.name
          ENV["ATLAS_PROFILE"] = profile
          db = Database.connect(profile: profile)
          payload = parse_json_payload(options[:payload])
          mission = Atlas::Mission::MissionRepository.new(db).find(mission_id)
          abort("Mission #{mission_id} not found") unless mission

          wf_path = options[:workflow] || workflow_path_for(db, mission)
          abort("Workflow path required (--workflow)") unless wf_path

          result = Atlas::Supervisor::RunWorkflow.new(db, on_complete: notify_proc).call(
            workflow_path: wf_path,
            mission_id: mission.id,
            resume_step: options[:step],
            human_payload: payload
          )
          abort(result.failure.message) if result.failure?

          finished = result.value![:workflow_run]
          puts "Mission #{mission.id} — #{finished.status}"
          finished.step_runs.each do |step_id, step|
            puts "  #{step_id}: #{step.status}"
          end
        end

        no_commands do
          def latest_mission_id(db)
            db[:missions].order(Sequel.desc(:created_at)).limit(1).get(:id)
          end

          def workflow_path_for(_db, mission)
            return nil unless mission.workflow_id

            root = ENV.fetch("ATLAS_ROOT", Dir.pwd)
            path = File.join(root, "examples/workflows", "#{mission.workflow_id}.yml")
            File.file?(path) ? path : nil
          end

          def parse_json_payload(raw)
            JSON.parse(raw)
          rescue JSON::ParserError => e
            raise Thor::Error, "invalid --payload JSON: #{e.message}"
          end

          def notify_proc
            lambda do |mission_id:, status:, summary: nil|
              MissionNotify.publish(mission_id: mission_id, status: status, summary: summary)
            end
          end
        end
      end

      class Workflow < Thor
        package_name "atlas workflow"

        def self.exit_on_failure?
          true
        end

        map "run" => :execute_workflow

        desc "run FILE", "Run a workflow YAML file via team supervisor"
        option :team, type: :string, desc: "Team id (resolves workflow defaults and paths)"
        option :input, type: :array, default: [],
                       desc: "Workflow input key=value (use --inputs-file or ATLAS_INPUT_* for dotted keys)"
        option :inputs_file, type: :string, desc: "YAML or JSON file with workflow inputs"
        option :checkpoint, type: :boolean, default: false, desc: "Create checkpoint after run"
        option :profile, aliases: "-p", type: :string
        def execute_workflow(file)
          profile = options[:profile] || Profile.name
          ENV["ATLAS_PROFILE"] = profile
          ENV["ATLAS_ROOT"] ||= Dir.pwd
          inputs = InputParser.merge_sources(
            option_pairs: options[:input],
            inputs_file: options[:inputs_file]
          )
          db = Database.connect(profile: profile)

          team_id = options[:team]
          if team_id && !File.file?(file)
            registry = Atlas::Team::TeamRegistry.new
            resolved = registry.resolve_workflow_path(team_id: team_id, workflow_ref: File.basename(file, ".yml"))
            abort(resolved.failure.message) if resolved.failure?

            file = resolved.value!
          end

          llm = build_llm_provider
          queue = Atlas::Supervisor::MissionQueue.new(db)

          result = Atlas::Supervisor::RunWorkflow.new(db, on_complete: notify_proc).call(
            workflow_path: file,
            inputs: inputs,
            team_id: team_id,
            checkpoint: options[:checkpoint],
            llm_provider: llm,
            mission_queue: queue
          )
          abort(result.failure.message) if result.failure?

          payload = result.value!
          workflow = payload[:workflow]
          mission = payload[:mission]
          finished_run = payload[:workflow_run]

          puts "Workflow #{workflow.id} mission #{mission.id} — #{finished_run.status}"
          finished_run.step_runs.each do |step_id, step|
            line = "  #{step_id}: #{step.status}"
            line += " — #{step.error}" if step.failed? && step.error
            puts line
          end
        end

        no_commands do
          def build_llm_provider
            Atlas::Runtime::ProviderFactory.build
          end

          def notify_proc
            lambda do |mission_id:, status:, summary: nil|
              MissionNotify.publish(mission_id: mission_id, status: status, summary: summary)
            end
          end
        end
      end
    end
  end
end

require "json"
