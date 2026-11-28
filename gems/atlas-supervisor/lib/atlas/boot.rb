# frozen_string_literal: true

require "atlas/plugins"

module Atlas
  # Unified composition root for CLI / gateway / workflow / cron / mcp surfaces.
  module Boot
    SURFACES = %i[cli gateway workflow cron mcp admin].freeze

    Result = Data.define(
      :surface,
      :registry,
      :hook_runner,
      :capability_context,
      :plugins,
      :plugin_result,
      :mcp_host,
      :skill_roots,
      :team_registry,
      :org_registry,
      :agent_registry,
      :role_tools
    )

    def self.for(
      surface:,
      enabled_plugins: nil,
      config_root: Dir.pwd,
      granted_capabilities: nil,
      shell_approval: nil,
      load_mcp: true,
      load_plugins: true,
      register_delegation: true
    )
      surface = surface.to_sym
      raise ArgumentError, "unknown surface: #{surface}" unless SURFACES.include?(surface)

      manifests = load_plugins ? load_plugin_manifests(enabled_plugins) : []
      hook_runner = build_hook_runner
      capability_context = capability_context_for(surface, granted_capabilities)

      registry = Atlas::Tools::Registry.new(
        granted_capabilities: granted_capabilities || Atlas::Tools::Capabilities::ALL,
        shell_approval: shell_approval,
        capability_context: capability_context,
        hook_runner: hook_runner,
        guardrails: Atlas::Tools::ParametricGuardrails.load_default
      )
      Atlas::Tools::Core.register_all(registry)
      Atlas::Supervisor::DelegationTools.register_all(registry) if register_delegation

      plugin_result = Atlas::Plugins::Registrar.new(manifests: manifests).apply!(registry: registry)
      if defined?(Atlas::Context::SkillCatalog)
        Atlas::Context::SkillCatalog.extra_roots = plugin_result.skill_roots
      end
      mcp_host = attach_mcp(registry, load_mcp: load_mcp, extra_servers: plugin_result.mcp_entries)

      team_registry = Atlas::Team::TeamRegistry.new(config_root: config_root)
      org_registry = Atlas::Team::OrgRegistry.new(config_root: config_root)
      agent_registry = Atlas::Team::AgentRegistry.new(config_root: config_root)
      role_tools = Atlas::Supervisor::RoleToolRegistry.new(
        base_registry: registry,
        team_registry: team_registry,
        agent_registry: agent_registry
      )

      Result.new(
        surface: surface,
        registry: registry,
        hook_runner: hook_runner,
        capability_context: capability_context,
        plugins: manifests,
        plugin_result: plugin_result,
        mcp_host: mcp_host,
        skill_roots: plugin_result.skill_roots,
        team_registry: team_registry,
        org_registry: org_registry,
        agent_registry: agent_registry,
        role_tools: role_tools
      )
    end

    def self.load_plugin_manifests(enabled)
      Atlas::Plugins::Loader.new.load_all!(enabled: enabled)
    rescue StandardError
      []
    end
    private_class_method :load_plugin_manifests

    def self.build_hook_runner
      script = Atlas::Tools::ScriptHookRunner.load_default
      plugin_hooks = lambda do |event, payload|
        if event.to_sym == :pre_llm_call && defined?(Atlas::Runtime::PreLlmRedaction)
          payload = Atlas::Runtime::PreLlmRedaction.call(payload)
        end
        next payload unless defined?(Atlas::Plugin)

        Atlas::Plugin.registry.run_hook(event, payload)
      end
      Atlas::Tools::CompositeHookRunner.new(script_runner: script, plugin_hooks: plugin_hooks)
    end
    private_class_method :build_hook_runner

    def self.capability_context_for(surface, granted)
      caps = granted || Atlas::Tools::Capabilities::ALL
      case surface
      when :gateway then Atlas::Tools::CapabilityContext.gateway(granted: caps)
      when :workflow then Atlas::Tools::CapabilityContext.workflow(granted: caps)
      when :mcp then Atlas::Tools::CapabilityContext.mcp(granted: caps)
      when :cron then Atlas::Tools::CapabilityContext.cron
      when :admin then Atlas::Tools::CapabilityContext.admin(granted: caps)
      else Atlas::Tools::CapabilityContext.cli(granted: caps)
      end
    end
    private_class_method :capability_context_for

    def self.attach_mcp(registry, load_mcp:, extra_servers:)
      return nil unless load_mcp

      require "atlas/mcp"
      host = Atlas::Mcp::Host.new
      host.start
      merge_extra_mcp(host, extra_servers) if extra_servers.any?
      host.register_into(registry)
      host
    rescue StandardError
      nil
    end
    private_class_method :attach_mcp

    def self.merge_extra_mcp(_host, _extra_servers)
      nil
    end
    private_class_method :merge_extra_mcp
  end
end
