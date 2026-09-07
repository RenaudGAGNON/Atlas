# frozen_string_literal: true

module Atlas
  module Tools
    # Builds execution-plane security kwargs from agent/role/surface (EPIC-50…55 wiring).
    module SessionSecurity
      module_function

      SECRET_ENV = /
        \A(.*?_)?(KEY|TOKEN|SECRET|PASSWORD|CREDENTIAL|PASS|PRIVATE)(_|\z)|
        \A(AWS_|GITHUB_|GH_|OPENROUTER_|ANTHROPIC_|OPENAI_|DATABASE_URL|SSH_AUTH_SOCK|MCP_)
      /xi

      SAFE_ENV_KEYS = %w[
        PATH HOME USER LANG LC_ALL TERM TMPDIR TMP TEMP SHELL PWD
        ATLAS_ROOT ATLAS_PROFILE ATLAS_HOME RACK_ENV
      ].freeze

      def build(
        surface: :cli,
        agent: nil,
        role: nil,
        subagent_depth: 0,
        cwd: Dir.pwd,
        base_path_policy: nil,
        audit: nil
      )
        profile = SecurityProfile.from_agent(agent || {}, role: role, surface: surface, subagent_depth: subagent_depth)
        network = NetworkProfile.load(profile.network_profile)
        egress = EgressProxy.new(profile: network, audit: audit || default_audit)
        runner = Sandbox::Resolver.new.for_profile(profile)
        broker = default_broker(profile)
        taint = TaintTracker.new(audit: audit || default_audit)
        path_policy = merge_path_policy(base_path_policy, profile, cwd)

        # microVM guests have no NIC by default — do not inject host proxy env
        network_env = profile.isolation == "microvm" ? {} : egress.network_env
        allow_hosts = if profile.isolation == "microvm"
                        []
                      else
                        (network.deny_all ? [] : network.allow_hosts)
                      end

        {
          security_profile: profile,
          sandbox_runner: runner,
          credential_broker: broker,
          taint_tracker: taint,
          network_env: network_env,
          allow_hosts: allow_hosts,
          path_policy: path_policy,
          egress_proxy: egress,
          isolation: isolation_info(profile, runner)
        }
      end

      # Operator-facing execution mode: host | process | container | firecracker
      def effective_mode(runner, profile: nil)
        kind = if runner.respond_to?(:isolation_kind)
                 runner.isolation_kind.to_s
               else
                 profile.respond_to?(:isolation) ? profile.isolation.to_s : "host"
               end
        case kind
        when "microvm" then "firecracker"
        when "container" then "container"
        when "process"
          if runner.is_a?(Sandbox::HostRunner)
            "host"
          elsif runner.respond_to?(:bubblewrap?) && runner.bubblewrap?
            "process"
          elsif runner.is_a?(Sandbox::ProcessSandbox)
            "host"
          else
            "process"
          end
        else
          kind.empty? ? "host" : kind
        end
      end

      def isolation_info(profile, runner)
        {
          "mode" => effective_mode(runner, profile: profile),
          "isolation" => profile.isolation,
          "trust" => profile.trust,
          "permission_preset" => profile.permission_preset,
          "network_profile" => profile.network_profile,
          "runner" => runner.class.name.split("::").last,
          "available" => runner.respond_to?(:available?) ? runner.available? : true
        }
      end

      def apply_to_context(ctx, **security)
        security = security.reject do |k, _|
          k == :egress_proxy || k == :isolation || k.to_s == "egress_proxy" || k.to_s == "isolation"
        end
        security.each do |key, value|
          ivar = "@#{key}"
          ctx.instance_variable_set(ivar, value) if ctx.instance_variable_defined?(ivar) || ctx.respond_to?(key)
        end
        ctx
      end

      def sanitize_host_env(extra = {})
        base = SAFE_ENV_KEYS.each_with_object({}) do |key, acc|
          val = ENV[key]
          acc[key] = val unless val.nil? || val.empty?
        end
        merged = base.merge(extra.to_h.transform_keys(&:to_s).transform_values(&:to_s))
        merged.reject { |k, _| secret_env_key?(k) && !SAFE_ENV_KEYS.include?(k) }
      end

      def secret_env_key?(key)
        key.to_s.match?(SECRET_ENV)
      end

      def host_shell_allowed?(profile = nil)
        return true if ENV["ATLAS_ALLOW_HOST_SHELL"] == "1"
        return true if ENV["RACK_ENV"] == "test"
        return true if ENV["ATLAS_AUTO_APPROVE"] == "1"
        return true if defined?(Atlas::Runtime::ProviderFactory) && Atlas::Runtime::ProviderFactory.dev_mock?

        profile.respond_to?(:trusted?) && profile.trusted?
      end

      def default_broker(profile)
        scopes = Array(profile.credential_scopes)
        if ENV["ATLAS_CREDENTIAL_BROKER"] == "env" || ENV["ATLAS_DEV_MOCK"] == "1"
          CredentialBrokers::EnvBroker.new(allowed_scopes: scopes)
        else
          CredentialBrokers::DenyAllBroker.new
        end
      end

      def merge_path_policy(base, profile, cwd)
        base ||= PathPolicy.open
        roots = profile.allow_write_roots(cwd)
        return base if roots.nil? # danger-full — keep base deny list only

        deny = base.instance_variable_get(:@deny_paths) || []
        # read-only → empty write roots (writable? false when roots empty? Wait - empty means unrestricted in PathPolicy!)
        # PathPolicy: return true if @allow_write_roots.empty? — so empty = unrestricted.
        # For read-only we need a sentinel that blocks all writes.
        if profile.read_only?
          PathPolicy.new(deny_paths: deny, allow_write_roots: ["__atlas_no_write__"])
        else
          PathPolicy.new(deny_paths: deny, allow_write_roots: Array(roots))
        end
      end

      def default_audit
        lambda do |event|
          warn "[atlas-security] #{event.inspect}" if ENV["ATLAS_SECURITY_AUDIT"] == "1"
        end
      end
    end
  end
end
