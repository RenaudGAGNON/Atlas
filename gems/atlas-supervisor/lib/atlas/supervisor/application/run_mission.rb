# frozen_string_literal: true

require "json"

module Atlas
  module Supervisor
    class RunMission
      include Atlas::Types::ResultMixin

      DEFAULT_TOKEN_ESTIMATE = 400

      def initialize(
        db,
        team_registry: nil,
        mission_repo: nil,
        blackboard_store: nil,
        start_mission: nil,
        on_complete: nil
      )
        @db = db
        @team_registry = team_registry || Atlas::Team::TeamRegistry.new
        @mission_repo = mission_repo || Atlas::Mission::MissionRepository.new(db)
        @blackboard = blackboard_store || Atlas::Mission::SequelBlackboardStore.new(db)
        @start_mission = start_mission || Atlas::Mission::StartMission.new(db, mission_repo: @mission_repo)
        @reject_counts = Hash.new(0)
        @on_complete = on_complete
      end

      def call(mission_id: nil, mission_path: nil, llm_provider: nil, continue: false)
        mission_result = load_mission(mission_id: mission_id, mission_path: mission_path, continue: continue)
        return mission_result if mission_result.failure?

        mission = mission_result.value!
        provider = llm_provider || build_mock_provider(mission)
        budget = BudgetTracker.new(
          mission_budget: mission.constraints["budget_tokens"] || mission.constraints[:budget_tokens]
        )

        loop do
          if budget.exhausted?
            return failure(Atlas::Types::BudgetExceededError.new("mission budget exhausted"))
          end

          runnable = runnable_steps(mission)
          break if runnable.empty?

          StepDispatcher.dispatch(runnable) do |step|
            execute_step(mission, step, provider, budget)
          end

          @mission_repo.save!(mission)
          sync_mission_status!(mission)
          break if terminal_mission?(mission)
        end

        notify_complete(mission) if terminal_mission?(mission)
        success(mission: mission, budget: budget)
      end

      private

      def load_mission(mission_id:, mission_path:, continue:)
        if continue && mission_id
          mission = @mission_repo.find(mission_id)
          return failure(Atlas::Types::NotFoundError.new("mission #{mission_id} not found")) unless mission

          return success(mission)
        end

        if mission_path
          started = @start_mission.call(path: mission_path, mission_id: mission_id)
          return started if started.failure?

          mission = started.value!
          MemoryContextWiring.ensure_project_layout!(mission)
          return success(mission)
        end

        if mission_id
          mission = @mission_repo.find(mission_id)
          return failure(Atlas::Types::NotFoundError.new("mission #{mission_id} not found")) unless mission

          return success(mission)
        end

        failure(Atlas::Types::ValidationError.new("mission_id or mission_path required"))
      end

      def runnable_steps(mission)
        mission.step_runs.select { |step| runnable?(mission, step) }
      end

      def runnable?(mission, step)
        return false unless step.pending?
        return false unless step.depends_on.all? { |dep| mission.step_run(dep)&.done? }

        true
      end

      def execute_step(mission, step, provider, budget)
        role = step.payload["role"] || step.payload[:role]
        step.advance!
        budget.record_tokens(DEFAULT_TOKEN_ESTIMATE)

        response = provider.complete(
          messages: [
            { role: :system, content: "role: #{role}" },
            { role: :user, content: mission.objective }
          ],
          model: "stub"
        )
        response = response.call if response.respond_to?(:call)

        agent_output = normalize_agent_output(response)
        if rejected?(agent_output)
          handle_reject(mission, step, agent_output)
        else
          step.complete!(output: agent_output)
          write_blackboard(mission, step, agent_output)
        end
      rescue Atlas::Types::ValidationError => e
        step.fail!(error: e.message)
      end

      def normalize_agent_output(response)
        case response
        when Hash
          if response.key?(:assistant_message)
            { status: :approved, content: response[:assistant_message] }
          else
            response.transform_keys(&:to_sym)
          end
        else
          { status: :approved, content: response.to_s }
        end
      end

      def rejected?(output)
        output.is_a?(Hash) && (output[:status] == :rejected || output["status"] == "rejected")
      end

      def handle_reject(mission, step, output)
        cfg = step.payload["on_reject"] || step.payload[:on_reject]
        unless cfg
          step.fail!(error: output)
          return
        end

        target_id = (cfg["retry"] || cfg[:retry]).to_s
        max_rejects = (cfg["max"] || cfg[:max] || 1).to_i
        @reject_counts[step.step_id] += 1

        if @reject_counts[step.step_id] <= max_rejects
          mission.step_run(target_id)&.instance_variable_set(:@status, Atlas::Mission::StepRunStatus::PENDING)
          step.instance_variable_set(:@status, Atlas::Mission::StepRunStatus::PENDING)
        else
          step.fail!(error: output.merge(reason: "on_reject max exceeded"))
        end
      end

      def write_blackboard(mission, step, output)
        section = role_section(step.payload["role"] || step.payload[:role])
        Atlas::Mission::UpdateBlackboard.new(blackboard_store: @blackboard).call(
          mission_id: mission.id,
          section: section,
          key: step.step_id,
          value: output
        )
      end

      def role_section(role)
        case role.to_s
        when "architect" then "decisions"
        when "developer" then "artifacts"
        when "reviewer" then "reviews"
        else "outputs"
        end
      end

      def sync_mission_status!(mission)
        return unless mission.step_runs.all? { |s| s.done? || s.failed? }

        if mission.step_runs.any?(&:failed?)
          mission.mark_failed!
        else
          mission.mark_completed!
        end
      end

      def terminal_mission?(mission)
        [Atlas::Mission::MissionStatus::COMPLETED, Atlas::Mission::MissionStatus::FAILED].include?(mission.status)
      end

      def notify_complete(mission)
        @on_complete&.call(
          mission_id: mission.id,
          status: mission.status,
          summary: mission.objective.to_s
        )
      rescue StandardError
        nil
      end

      def build_mock_provider(_mission)
        return Atlas::Runtime::ProviderFactory.build if Atlas::Runtime::ProviderFactory.openai_configured?
        llm = Atlas::Workflow::StubLlmProvider.new
        llm.register("architect") do
          { status: :approved, content: "OAuth design: use PKCE flow with refresh tokens" }
        end
        llm.register("developer") do
          { status: :approved, content: "OAuth implementation complete with tests" }
        end

        review_count = 0
        llm.register("reviewer") do
          review_count += 1
          if review_count < 2
            { status: :rejected, content: "Missing error handling on token refresh" }
          else
            { status: :approved, content: "Approved after fixes" }
          end
        end

        llm
      end
    end
  end
end
