# frozen_string_literal: true

module Atlas
  module Tools
    module Sandbox
      # Picks sandbox backend from isolation level (EPIC-51 / EPIC-54 / EPIC-65).
      # Firecracker (microvm) is the strong boundary for untrusted workloads.
      # kern is only an optional accelerator for the container rung — not a microvm substitute.
      class Resolver
        def initialize(
          host: HostRunner.new,
          process: nil,
          container: nil,
          kern: nil,
          microvm: MicrovmSandbox.new
        )
          @host = host
          @process = process
          @kern = kern || KernSandbox.new
          @container = container || ContainerSandbox.new
          @microvm = microvm
        end

        def for_profile(profile)
          isolation = profile.respond_to?(:isolation) ? profile.isolation : profile.to_s
          case isolation.to_s
          when "microvm"
            pick(@microvm, fallback_message: "microvm unavailable")
          when "container"
            container_runner
          else
            runner = @process || ProcessSandbox.new(fallback: @host, profile: profile)
            if runner.is_a?(ProcessSandbox) && @process.nil?
              runner = ProcessSandbox.new(fallback: @host, profile: profile)
            end
            pick(runner, fallback_message: "process sandbox unavailable")
          end
        end

        def default
          ProcessSandbox.new(fallback: @host)
        end

        private

        def container_runner
          # Prefer kern (fast rootless OCI) then podman/docker.
          return @kern if @kern.available?
          return @container if @container.available?

          UnavailableRunner.new(reason: "container unavailable (kern/podman/docker missing)", kind: "container")
        end

        def pick(runner, fallback_message:)
          return runner if runner.available?

          UnavailableRunner.new(reason: fallback_message, kind: runner.isolation_kind)
        end
      end

      class UnavailableRunner
        include Atlas::Ports::SandboxRunner

        def initialize(reason:, kind:)
          @reason = reason
          @kind = kind
        end

        def available?
          false
        end

        def isolation_kind
          @kind
        end

        def exec(command:, cwd:, env: {}, network_env: {})
          Result.denied("#{@reason} (command refused: #{command})")
        end

        def spawn_session(workspace:, profile: nil)
          nil
        end

        def teardown(_session_id = nil)
          true
        end
      end
    end
  end
end
