# frozen_string_literal: true

require "open3"
require "securerandom"

module Atlas
  module Tools
    module Sandbox
      # OCI container backend (EPIC-54). Fail-closed when podman/docker absent.
      class ContainerSandbox
        include Atlas::Ports::SandboxRunner

        FORBIDDEN_MOUNTS = %w[/home /var/run/docker.sock /run/docker.sock].freeze

        def available?
          runtime != nil
        end

        def isolation_kind
          "container"
        end

        def exec(command:, cwd:, env: {}, network_env: {})
          return Result.denied("container sandbox unavailable (podman/docker missing)") unless available?

          workspace = File.expand_path(cwd.to_s)
          return Result.denied("forbidden mount") if FORBIDDEN_MOUNTS.any? { |m| workspace == m || workspace.start_with?("#{m}/") }

          rt = runtime
          args = [
            rt, "run", "--rm",
            "--network", network_env.empty? ? "none" : "bridge",
            "-v", "#{workspace}:#{workspace}:rw",
            "-w", workspace
          ]
          stringify(env).merge(stringify(network_env)).each { |k, v| args += ["-e", "#{k}=#{v}"] }
          args += ["alpine:3.20", "sh", "-lc", command.to_s]

          stdout, stderr, status = Open3.capture3(*args)
          Result.ok(stdout: stdout, stderr: stderr, exit_status: status.exitstatus)
        rescue StandardError => e
          Result.denied("container sandbox error: #{e.message}")
        end

        def spawn_session(workspace:, profile: nil)
          return nil unless available?

          { id: SecureRandom.hex(8), workspace: workspace.to_s, profile: profile, backend: "container" }
        end

        def teardown(_session_id = nil)
          true
        end

        private

        def runtime
          return @runtime if defined?(@runtime)

          @runtime = if system("command", "-v", "podman", out: File::NULL, err: File::NULL)
                       "podman"
                     elsif system("command", "-v", "docker", out: File::NULL, err: File::NULL)
                       "docker"
                     end
        end

        def stringify(hash)
          hash.to_h.transform_keys(&:to_s).transform_values(&:to_s)
        end
      end
    end
  end
end
