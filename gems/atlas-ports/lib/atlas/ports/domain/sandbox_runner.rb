# frozen_string_literal: true

module Atlas
  module Ports
    # Execution-plane sandbox (EPIC-51). PolicyGate decides; SandboxRunner enforces blast radius.
    module SandboxRunner
      Result = Data.define(:ok, :stdout, :stderr, :exit_status, :reason) do
        def self.ok(stdout:, exit_status: 0, stderr: "")
          new(ok: true, stdout: stdout.to_s, stderr: stderr.to_s, exit_status: exit_status, reason: nil)
        end

        def self.denied(reason)
          new(ok: false, stdout: "", stderr: "", exit_status: nil, reason: reason.to_s)
        end
      end

      def available?
        raise NotImplementedError, "#{self.class}#available?"
      end

      def isolation_kind
        raise NotImplementedError, "#{self.class}#isolation_kind"
      end

      def exec(command:, cwd:, env: {}, network_env: {})
        raise NotImplementedError, "#{self.class}#exec"
      end

      def spawn_session(workspace:, profile: nil)
        raise NotImplementedError, "#{self.class}#spawn_session"
      end

      def teardown(session_id = nil)
        raise NotImplementedError, "#{self.class}#teardown"
      end
    end
  end
end
