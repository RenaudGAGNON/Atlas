# frozen_string_literal: true

require "fileutils"
require "yaml"

module Atlas
  module Team
    # CRUD for config/agents/<id>.yml (+ optional soul .md).
    class AgentRegistry
      include Atlas::Types::ResultMixin

      def initialize(config_root: nil)
        @config_root = config_root || default_config_root
        @agents = nil
      end

      def list(enabled_only: false)
        load!
        values = @agents.values
        values = values.select(&:enabled) if enabled_only
        values.sort_by(&:id)
      end

      def find(id)
        load!
        agent = @agents[id.to_s]
        return failure(Atlas::Types::NotFoundError.new("agent #{id} not found")) unless agent

        success(agent)
      end

      def resolve_binding(surface:, channel_id:)
        load!
        @agents.values.find do |agent|
          agent.enabled && agent.bound_to?(surface: surface, channel_id: channel_id)
        end
      end

      def reload!
        @agents = nil
        load!
        self
      end

      def create!(attrs)
        id = attrs[:id] || attrs["id"]
        raise Atlas::Types::ValidationError, "id required" if id.to_s.strip.empty?
        raise Atlas::Types::ValidationError, "agent #{id} already exists" if File.file?(agent_yml_path(id))

        agent = build_agent(attrs.merge(id: id))
        persist!(agent, soul_body: attrs[:soul] || attrs["soul"])
        ensure_memory_layout!(agent)
        reload!
        agent
      end

      def update!(id, attrs)
        existing = find(id)
        raise existing.failure if existing.failure?

        current = existing.value!
        merged = current.to_h.merge(stringify_keys(attrs))
        merged["id"] = current.id
        agent = build_agent(merged)
        persist!(agent, soul_body: attrs[:soul] || attrs["soul"])
        ensure_memory_layout!(agent)
        reload!
        agent
      end

      def delete!(id)
        path = agent_yml_path(id)
        raise Atlas::Types::NotFoundError, "agent #{id} not found" unless File.file?(path)

        File.delete(path)
        soul = agent_soul_path(id)
        File.delete(soul) if File.file?(soul)
        reload!
        true
      end

      def load_soul(agent)
        return "" unless agent

        candidates = [
          agent.soul_path && File.join(@config_root, "config", agent.soul_path),
          agent_soul_path(agent.id),
          File.join(@config_root, "config/roles", "#{agent.role}.md")
        ].compact
        path = candidates.find { |p| File.file?(p) }
        path ? File.read(path) : ""
      end

      def soul_present?(agent)
        !load_soul(agent).to_s.strip.empty?
      end

      private

      def load!
        return if @agents

        @agents = {}
        dir = File.join(@config_root, "config/agents")
        FileUtils.mkdir_p(dir)
        Dir.glob(File.join(dir, "*.yml")).each do |path|
          agent = load_file(path)
          @agents[agent.id] = agent if agent
        end
      end

      def load_file(path)
        raw = YAML.safe_load_file(path) || {}
        data = raw["agent"] || raw[:agent] || raw
        build_agent(data)
      rescue StandardError
        nil
      end

      def build_agent(attrs)
        h = stringify_keys(attrs)
        id = h["id"].to_s
        AgentDefinition.new(
          id: id,
          name: h["name"],
          role: h["role"] || id,
          team: h["team"],
          soul_path: h["soul_path"] || "agents/#{id}.md",
          memory_scope: h["memory_scope"] || "agent:#{id}",
          bindings: Array(h["bindings"]),
          enabled: h.key?("enabled") ? h["enabled"] : true,
          description: h["description"],
          model: h["model"],
          trust: h["trust"],
          isolation: h["isolation"],
          permission_preset: h["permission_preset"],
          network_profile: h["network_profile"],
          credential_scopes: h["credential_scopes"],
          memory: h["memory"],
          tools_allow: h["tools"] || h["tools_allow"],
          tools_deny: h["tools"].is_a?(Hash) ? nil : h["tools_deny"]
        )
      end

      def persist!(agent, soul_body: nil)
        dir = File.join(@config_root, "config/agents")
        FileUtils.mkdir_p(dir)
        File.write(agent_yml_path(agent.id), YAML.dump({ "agent" => agent.to_h }))
        return if soul_body.nil?

        File.write(agent_soul_path(agent.id), soul_body.to_s)
      end

      def ensure_memory_layout!(agent)
        return unless defined?(Atlas::Memory::ProjectMemoryLayout)

        Atlas::Memory::ProjectMemoryLayout.new.call(
          project_slug: agent.team || "default",
          agent_id: agent.id
        )
      rescue StandardError
        nil
      end

      def agent_yml_path(id)
        File.join(@config_root, "config/agents", "#{id}.yml")
      end

      def agent_soul_path(id)
        File.join(@config_root, "config/agents", "#{id}.md")
      end

      def stringify_keys(value)
        case value
        when Hash then value.to_h { |k, v| [k.to_s, stringify_keys(v)] }
        when Array then value.map { |v| stringify_keys(v) }
        else value
        end
      end

      def default_config_root
        env = ENV.fetch("ATLAS_ROOT", nil)
        return File.expand_path(env) if env && !env.empty?

        candidate = File.expand_path("../../../../../..", __dir__)
        File.directory?(File.join(candidate, "config")) ? candidate : Dir.pwd
      end
    end
  end
end
