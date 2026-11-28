# frozen_string_literal: true

module Atlas
  module Team
    # First-class agent: role/team + soul + memory scope + surface bindings + security profile.
    class AgentDefinition
      Binding = Data.define(:surface, :channel_id, :meta) do
        def self.from(raw)
          hash = raw.is_a?(Hash) ? raw.transform_keys(&:to_s) : {}
          new(
            surface: (hash["surface"] || "discord").to_s,
            channel_id: hash["channel_id"].to_s,
            meta: (hash["meta"] || {}).transform_keys(&:to_s)
          )
        end

        def to_h
          { "surface" => surface, "channel_id" => channel_id, "meta" => meta }.compact
        end
      end

      attr_reader :id, :name, :role, :team, :soul_path, :memory_scope, :bindings, :enabled, :description, :model,
                  :trust, :isolation, :permission_preset, :network_profile, :credential_scopes, :memory,
                  :tools_allow, :tools_deny

      def initialize(
        id:,
        name: nil,
        role:,
        team: nil,
        soul_path: nil,
        memory_scope: nil,
        bindings: [],
        enabled: true,
        description: nil,
        model: nil,
        trust: nil,
        isolation: nil,
        permission_preset: nil,
        network_profile: nil,
        credential_scopes: nil,
        memory: nil,
        tools_allow: nil,
        tools_deny: nil
      )
        @id = id.to_s
        @name = (name || @id).to_s
        @role = role.to_s
        @team = team&.to_s
        @soul_path = soul_path&.to_s
        @memory_scope = (memory_scope || "agent:#{@id}").to_s
        @bindings = Array(bindings).map { |b| b.is_a?(Binding) ? b : Binding.from(b) }
        @enabled = enabled != false
        @description = description.to_s
        @model = model&.to_s
        @trust = trust&.to_s
        @isolation = isolation&.to_s
        @permission_preset = permission_preset&.to_s
        @network_profile = network_profile&.to_s
        @credential_scopes = Array(credential_scopes).map(&:to_s)
        @memory = normalize_memory(memory)
        allow, deny = normalize_tools(tools_allow, tools_deny)
        @tools_allow = allow
        @tools_deny = deny
      end

      def cross_conversation?
        @memory["cross_conversation"] == true
      end

      def bound_to?(surface:, channel_id:)
        @bindings.any? do |binding|
          binding.surface == surface.to_s && binding.channel_id == channel_id.to_s
        end
      end

      def discord_channels
        @bindings.select { |b| b.surface == "discord" }.map(&:channel_id)
      end

      def to_h
        {
          "id" => id,
          "name" => name,
          "role" => role,
          "team" => team,
          "soul_path" => soul_path,
          "memory_scope" => memory_scope,
          "bindings" => bindings.map(&:to_h),
          "enabled" => enabled,
          "description" => description,
          "model" => model,
          "trust" => trust,
          "isolation" => isolation,
          "permission_preset" => permission_preset,
          "network_profile" => network_profile,
          "credential_scopes" => credential_scopes,
          "memory" => memory,
          "tools" => tools_hash
        }.compact.then do |h|
          h.delete("credential_scopes") if credential_scopes.empty?
          h.delete("memory") if memory.empty? || memory == { "cross_conversation" => false }
          h.delete("tools") if tools_hash.empty?
          %w[trust isolation permission_preset network_profile].each do |k|
            h.delete(k) if h[k].nil? || h[k].to_s.empty?
          end
          h
        end
      end

      private

      def tools_hash
        out = {}
        out["allow"] = tools_allow if tools_allow.any?
        out["deny"] = tools_deny if tools_deny.any?
        out
      end

      def normalize_tools(allow_raw, deny_raw)
        # Accept either explicit arrays or tools: { allow:, deny: } via caller.
        if allow_raw.is_a?(Hash)
          h = allow_raw.transform_keys(&:to_s)
          return [Array(h["allow"]).map(&:to_s), Array(h["deny"]).map(&:to_s)]
        end
        [Array(allow_raw).map(&:to_s), Array(deny_raw).map(&:to_s)]
      end

      def normalize_memory(raw)
        hash = raw.is_a?(Hash) ? raw.transform_keys(&:to_s) : {}
        {
          "cross_conversation" => hash["cross_conversation"] == true
        }
      end
    end
  end
end
