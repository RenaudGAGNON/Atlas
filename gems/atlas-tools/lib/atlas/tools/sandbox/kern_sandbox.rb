# frozen_string_literal: true

require "open3"
require "securerandom"

module Atlas
  module Tools
    module Sandbox
      # Rootless OCI box via [kern](https://getkern.dev) (EPIC-65).
      # Prefer kern for container-class isolation when the binary is present.
      class KernSandbox
        include Atlas::Ports::SandboxRunner

        FORBIDDEN_MOUNTS = %w[/home /var/run/docker.sock /run/docker.sock /etc /root].freeze
        DEFAULT_IMAGE = "alpine:3.20"
        DEFAULT_MEMORY = "256m"
        DEFAULT_PROFILE = "untrusted"

        def initialize(image: nil, memory: nil, security_profile: nil, binary: "kern")
          @image = image || ENV.fetch("ATLAS_KERN_IMAGE", DEFAULT_IMAGE)
          @memory = memory || ENV.fetch("ATLAS_KERN_MEMORY", DEFAULT_MEMORY)
          @security_profile = security_profile || ENV.fetch("ATLAS_KERN_SECURITY_PROFILE", DEFAULT_PROFILE)
          @binary = binary
        end

        def available?
          return @available if defined?(@available)

          @available = !!system("command", "-v", @binary, out: File::NULL, err: File::NULL)
        end

        def isolation_kind
          "container"
        end

        def backend_name
          "kern"
        end

        def exec(command:, cwd:, env: {}, network_env: {})
          return Result.denied("kern sandbox unavailable (install: https://getkern.dev/#install)") unless available?

          workspace = File.expand_path(cwd.to_s)
          return Result.denied("forbidden mount") if forbidden_mount?(workspace)

          args = [
            @binary, "box", "job",
            "--image", @image.to_s,
            "--security-profile", @security_profile.to_s,
            "--memory", @memory.to_s,
            "-v", "#{workspace}:#{workspace}",
            "-w", workspace
          ]
          # Network off unless egress env is explicitly provided (agent network_profile).
          args += ["--net", "none"] if network_env.nil? || network_env.empty?

          stringify(env).merge(stringify(network_env)).each do |key, value|
            args += ["-e", "#{key}=#{value}"]
          end
          args += ["--", "sh", "-lc", command.to_s]

          stdout, stderr, status = Open3.capture3(*args)
          Result.ok(stdout: stdout, stderr: stderr, exit_status: status.exitstatus)
        rescue StandardError => e
          Result.denied("kern sandbox error: #{e.message}")
        end

        def spawn_session(workspace:, profile: nil)
          return nil unless available?

          {
            id: SecureRandom.hex(8),
            workspace: workspace.to_s,
            profile: profile,
            backend: "kern",
            image: @image
          }
        end

        def teardown(_session_id = nil)
          true
        end

        private

        def forbidden_mount?(workspace)
          FORBIDDEN_MOUNTS.any? { |m| workspace == m || workspace.start_with?("#{m}/") }
        end

        def stringify(hash)
          hash.to_h.transform_keys(&:to_s).transform_values(&:to_s)
        end
      end
    end
  end
end
