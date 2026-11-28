# frozen_string_literal: true

module Atlas
  module Tools
    class ExecutionContext
      # Shared mutable counter so DispatchPipeline copies keep the same budget.
      SpawnBudget = Struct.new(:count) do
        def increment!
          self.count = count.to_i + 1
        end
      end

      attr_reader :cwd, :memory_store, :todos, :shell_approval, :session_id, :team_id, :role, :subagent_depth,
                  :blackboard, :trace_id, :parent_span_id, :escalate_count, :delegation_bus,
                  :path_policy, :allow_hosts, :spawn_budget, :sandbox_runner, :security_profile,
                  :credential_broker, :network_env, :taint_tracker, :policy_action_digest, :desktop_driver

      def initialize(
        cwd: Dir.pwd,
        memory_store: nil,
        todos: nil,
        shell_approval: nil,
        session_id: nil,
        team_id: nil,
        role: nil,
        subagent_depth: 0,
        blackboard: nil,
        trace_id: nil,
        parent_span_id: nil,
        escalate_count: 0,
        delegation_bus: nil,
        path_policy: nil,
        allow_hosts: nil,
        spawn_budget: nil,
        sandbox_runner: nil,
        security_profile: nil,
        credential_broker: nil,
        network_env: nil,
        taint_tracker: nil,
        policy_action_digest: nil,
        desktop_driver: nil
      )
        @cwd = cwd
        @memory_store = memory_store || NullMemoryStore.new
        @todos = todos || []
        @shell_approval = shell_approval || ShellApproval::AutoApprove.new
        @session_id = session_id
        @team_id = team_id
        @role = role
        @subagent_depth = subagent_depth.to_i
        @blackboard = blackboard || {}
        @trace_id = trace_id
        @parent_span_id = parent_span_id
        @escalate_count = escalate_count.to_i
        @delegation_bus = delegation_bus
        @path_policy = path_policy
        @allow_hosts = Array(allow_hosts)
        @spawn_budget = spawn_budget || SpawnBudget.new(0)
        @sandbox_runner = sandbox_runner || Sandbox::HostRunner.new
        @security_profile = security_profile
        @credential_broker = credential_broker
        @network_env = network_env || {}
        @taint_tracker = taint_tracker
        @policy_action_digest = policy_action_digest
        @desktop_driver = desktop_driver || Desktop.resolve
      end

      def subagent_spawn_count
        spawn_budget.count.to_i
      end

      def increment_subagent_spawn!
        spawn_budget.increment!
      end

      class NullMemoryStore
        def recall(query:, scope:, limit: 10)
          []
        end

        def retain(content:, scope:, cognitive_type:, metadata: {})
          { retained: false, stub: true }
        end
      end
    end
  end
end
