# frozen_string_literal: true

module Atlas
  module Plugins
    # Applies plugin.yaml registration targets against a tool registry / skill catalog.
    class Registrar
      Result = Data.define(:removed_tools, :skill_roots, :mcp_entries, :gateway_class, :admin_extensions)

      def initialize(manifests:)
        @manifests = Array(manifests)
      end

      def apply!(registry:)
        removed = []
        skill_roots = []
        mcp_entries = []
        gateway_class = nil
        admin_extensions = []

        @manifests.each do |manifest|
          removed.concat(enforce_tool_capabilities!(registry, manifest))
          skill_roots.concat(Array(manifest[:skills]).map { |p| expand_path(p, manifest[:root]) })
          mcp_entries.concat(Array(manifest[:mcp]))
          gateway_class ||= manifest[:gateway]
          admin_extensions << build_admin_extension(manifest) if manifest[:admin]
        end

        Result.new(
          removed_tools: removed.uniq,
          skill_roots: skill_roots.uniq,
          mcp_entries: mcp_entries,
          gateway_class: gateway_class,
          admin_extensions: admin_extensions.compact
        )
      end

      private

      def build_admin_extension(manifest)
        admin = manifest[:admin]
        return nil unless admin.is_a?(Hash)

        {
          name: manifest[:name],
          menu: Array(admin[:menu] || admin["menu"]),
          api: admin[:api] || admin["api"] || {},
          ui: admin[:ui] || admin["ui"] || {},
          root: manifest[:root]
        }
      end

      def enforce_tool_capabilities!(registry, manifest)
        declared = Array(manifest[:capabilities]).map(&:to_s)
        return [] if declared.empty?
        return [] unless registry.respond_to?(:unregister)

        removed = []
        Array(manifest[:tools]).each do |tool_name|
          definition = registry.definition_for(tool_name)
          next unless definition

          missing = definition.capabilities.map(&:to_s) - declared
          next if missing.empty?

          registry.unregister(tool_name)
          removed << tool_name.to_s
        end
        removed
      end

      def expand_path(path, root)
        return path if path.to_s.start_with?("/")

        File.expand_path(path.to_s, root)
      end
    end
  end
end
