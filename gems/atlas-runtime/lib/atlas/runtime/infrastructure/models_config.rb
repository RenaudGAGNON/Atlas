# frozen_string_literal: true

require "yaml"

module Atlas
  module Runtime
    # @deprecated Prefer LlmConfig — kept for callers loading flat models map.
    module ModelsConfig
      module_function

      def load(config_root: nil)
        LlmConfig.load(config_root: config_root)["models"] || {}
      end

      def resolve_path(config_root = nil)
        LlmConfig.legacy_models_path(config_root)
      end
    end
  end
end
