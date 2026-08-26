# frozen_string_literal: true

module Atlas
  module Team
    # First-class agent: role/team + soul + memory scope + surface bindings.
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

      attr_reader :id, :name, :role, :team, :soul_path, :memory_scope, :bindings, :enabled, :description

      def initialize(
        id:,
        name: nil,
        role:,
        team: nil,
        soul_path: nil,
        memory_scope: nil,
        bindings: [],
        enabled: true,
        description: nil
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
          "description" => description
        }.compact
      end
    end
  end
end
