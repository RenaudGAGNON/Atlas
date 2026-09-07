# frozen_string_literal: true

require "open3"
require "securerandom"

module Atlas
  module Tools
    module Sandbox
      # Host process runner with sanitized ENV (no long-lived secrets — EPIC-53).
      class HostRunner
        include Atlas::Ports::SandboxRunner

        def available?
          true
        end

        def isolation_kind
          "process"
        end

        def exec(command:, cwd:, env: {}, network_env: {})
          merged = SessionSecurity.sanitize_host_env(
            stringify(env).merge(stringify(network_env))
          )
          stdout, stderr, status = Open3.capture3(
            merged,
            command.to_s,
            unsetenv_others: true,
            chdir: cwd.to_s
          )
          Result.ok(stdout: stdout, stderr: stderr, exit_status: status.exitstatus)
        rescue StandardError => e
          Result.denied("host runner error: #{e.message}")
        end

        def spawn_session(workspace:, profile: nil)
          { id: SecureRandom.hex(8), workspace: workspace.to_s, profile: profile }
        end

        def teardown(_session_id = nil)
          true
        end

        private

        def stringify(hash)
          hash.to_h.transform_keys(&:to_s).transform_values(&:to_s)
        end
      end
    end
  end
end
