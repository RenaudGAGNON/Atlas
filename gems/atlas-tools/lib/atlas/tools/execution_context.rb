# frozen_string_literal: true

module Atlas
  module Tools
    class ExecutionContext
      attr_reader :cwd, :memory_store, :todos, :shell_approval

      def initialize(cwd: Dir.pwd, memory_store: nil, todos: nil, shell_approval: nil)
        @cwd = cwd
        @memory_store = memory_store || NullMemoryStore.new
        @todos = todos || []
        @shell_approval = shell_approval || ShellApproval::AutoApprove.new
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
