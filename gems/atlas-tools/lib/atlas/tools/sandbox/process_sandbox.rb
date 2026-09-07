# frozen_string_literal: true

require "open3"
require "securerandom"

module Atlas
  module Tools
    module Sandbox
      # Process sandbox via bubblewrap when available (EPIC-51).
      # Without bwrap: HostRunner only if SessionSecurity.host_shell_allowed?(profile); else deny.
      class ProcessSandbox
        include Atlas::Ports::SandboxRunner

        def initialize(fallback: nil, profile: nil)
          @fallback = fallback
          @profile = profile
        end

        def available?
          bwrap? || (fallback_allowed? && @fallback&.available?)
        end

        def bubblewrap?
          bwrap?
        end

        def isolation_kind
          "process"
        end

        def exec(command:, cwd:, env: {}, network_env: {})
          if bwrap?
            return bwrap_exec(command: command, cwd: cwd, env: env, network_env: network_env)
          end

          if fallback_allowed? && @fallback
            return @fallback.exec(command: command, cwd: cwd, env: env, network_env: network_env)
          end

          Result.denied(
            "process sandbox unavailable (bwrap missing; set ATLAS_ALLOW_HOST_SHELL=1 for trusted host fallback)"
          )
        end

        def spawn_session(workspace:, profile: nil)
          @profile = profile if profile
          { id: SecureRandom.hex(8), workspace: workspace.to_s, profile: profile, backend: "process" }
        end

        def teardown(_session_id = nil)
          true
        end

        private

        def fallback_allowed?
          SessionSecurity.host_shell_allowed?(@profile)
        end

        def bwrap?
          return @bwrap if defined?(@bwrap)

          @bwrap = system("command", "-v", "bwrap", out: File::NULL, err: File::NULL)
        end

        def bwrap_exec(command:, cwd:, env:, network_env:)
          workspace = File.expand_path(cwd.to_s)
          args = [
            "bwrap",
            "--die-with-parent",
            "--unshare-pid",
            "--ro-bind", "/usr", "/usr",
            "--ro-bind", "/bin", "/bin",
            "--ro-bind", "/lib", "/lib",
            "--ro-bind-try", "/lib64", "/lib64",
            "--ro-bind-try", "/etc/resolv.conf", "/etc/resolv.conf",
            "--bind", workspace, workspace,
            "--chdir", workspace,
            "--dev", "/dev",
            "--proc", "/proc",
            "--tmpfs", "/tmp",
            "--clearenv"
          ]
          args += %w[--unshare-net] if network_env.nil? || network_env.empty?

          clean = SessionSecurity.sanitize_host_env(stringify(env).merge(stringify(network_env)))
          clean.each { |k, v| args += ["--setenv", k, v] }
          args += %w[--] + ["bash", "-lc", command.to_s]

          stdout, stderr, status = Open3.capture3(*args)
          Result.ok(stdout: stdout, stderr: stderr, exit_status: status.exitstatus)
        rescue StandardError => e
          Result.denied("process sandbox error: #{e.message}")
        end

        def stringify(hash)
          hash.to_h.transform_keys(&:to_s).transform_values(&:to_s)
        end
      end
    end
  end
end
