# frozen_string_literal: true

require "yaml"

module Atlas
  module Runtime
    # Loads `tools:` from config/atlas.yml (cwd or ATLAS_CONFIG_ROOT).
    module ToolsConfig
      module_function

      def load(config_root: nil)
        path = resolve_path(config_root)
        return {} unless File.file?(path)

        raw = YAML.safe_load_file(path, symbolize_names: true) || {}
        raw[:tools] || {}
      rescue StandardError
        {}
      end

      def resolve_path(config_root = nil)
        root = config_root || ENV.fetch("ATLAS_CONFIG_ROOT", nil) || Dir.pwd
        candidate = File.join(root, "config/atlas.yml")
        return candidate if File.file?(candidate)

        File.expand_path("../../../../../../config/atlas.yml", __dir__)
      end
    end
  end
end
