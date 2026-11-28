# frozen_string_literal: true

require "yaml"

module Atlas
  module Tools
    # Discovers reusable Ruby tool packs under a dedicated directory (tools/packs).
    #
    # Layout:
    #   tools/packs/<pack_id>/pack.yml
    #   tools/packs/<pack_id>/tools/*.rb   # Atlas.tool("pack.name") { ... }
    class ToolPackLoader
      Pack = Data.define(:id, :version, :description, :root, :tools, :roles, :agents)
      ToolRef = Data.define(:name, :file, :capabilities, :require_approval, :description)

      class << self
        def capture_definition!(definition)
          @last_definition = definition
          definition
        end

        def last_definition
          @last_definition
        end

        def clear_last_definition!
          @last_definition = nil
        end
      end

      def initialize(roots: nil, enabled_packs: nil, config_path: nil)
        @config = load_config(config_path)
        @roots = Array(roots || @config.dig("tools", "roots") || ["tools/packs"]).map { |r| File.expand_path(r) }
        enabled = enabled_packs || @config.dig("tools", "enabled_packs")
        @enabled = enabled.nil? ? nil : Array(enabled).map(&:to_s)
      end

      def discover
        @roots.flat_map { |root| discover_root(root) }.uniq(&:id)
      end

      def register_all!(registry)
        discover.each do |pack|
          next if @enabled && !@enabled.include?(pack.id)

          pack.tools.each do |tool|
            path = File.expand_path(tool.file, pack.root)
            unless File.file?(path)
              warn "[atlas-tools] pack #{pack.id}: missing #{tool.file}"
              next
            end

            definition = load_tool_file(path)
            next unless definition

            if definition.name != tool.name
              warn "[atlas-tools] pack #{pack.id}: expected tool #{tool.name}, got #{definition.name} in #{tool.file}"
            end
            registry.register(definition.name, definition)
          end
        end
        registry
      end

      def tool_names
        discover.flat_map { |p| p.tools.map(&:name) }
      end

      def pack_for_tool(name)
        discover.find { |p| p.tools.any? { |t| t.name == name.to_s } }
      end

      private

      def load_config(path)
        file = path || default_config_path
        return {} unless File.file?(file)

        YAML.safe_load_file(file) || {}
      rescue StandardError
        {}
      end

      def default_config_path
        candidates = [
          File.expand_path("config/tools.yml", Dir.pwd),
          File.expand_path("../../../../../../config/tools.yml", __dir__)
        ]
        candidates.find { |p| File.file?(p) }
      end

      def discover_root(root)
        return [] unless Dir.exist?(root)

        Dir.glob(File.join(root, "*/pack.yml")).filter_map { |manifest| parse_pack(manifest) }
      end

      def parse_pack(manifest_path)
        raw = YAML.safe_load_file(manifest_path) || {}
        root = File.dirname(manifest_path)
        id = (raw["pack"] || File.basename(root)).to_s
        tools = Array(raw["tools"]).map do |t|
          h = t.is_a?(Hash) ? t.transform_keys(&:to_s) : {}
          ToolRef.new(
            name: h.fetch("name").to_s,
            file: h.fetch("file").to_s,
            capabilities: Array(h["capabilities"]).map(&:to_s),
            require_approval: h["require_approval"] == true,
            description: h["description"].to_s
          )
        end
        Pack.new(
          id: id,
          version: (raw["version"] || "0.1.0").to_s,
          description: raw["description"].to_s,
          root: root,
          tools: tools,
          roles: Array(raw["roles"]).map(&:to_s),
          agents: Array(raw["agents"]).map(&:to_s)
        )
      rescue StandardError => e
        warn "[atlas-tools] invalid pack #{manifest_path}: #{e.message}"
        nil
      end

      def load_tool_file(path)
        self.class.clear_last_definition!
        load(path)
        definition = self.class.last_definition
        definition.is_a?(Definition) ? definition : nil
      rescue StandardError => e
        warn "[atlas-tools] failed to load #{path}: #{e.message}"
        nil
      end
    end
  end
end
