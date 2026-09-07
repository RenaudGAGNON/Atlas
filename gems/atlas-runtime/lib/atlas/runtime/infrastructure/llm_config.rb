# frozen_string_literal: true

require "yaml"
require "fileutils"

module Atlas
  module Runtime
    # Loads unified `llm:` from config/llm.yml (providers + models).
    # Falls back to legacy config/models.yml when llm.yml is absent.
    module LlmConfig
      DEFAULT_PROVIDERS = {
        "openrouter" => {
          "label" => "OpenRouter",
          "base_url" => "https://openrouter.ai/api/v1",
          "api_key_env" => "OPENROUTER_API_KEY"
        },
        "openai" => {
          "label" => "OpenAI",
          "base_url" => "https://api.openai.com/v1",
          "api_key_env" => "OPENAI_API_KEY"
        }
      }.freeze

      module_function

      def load(config_root: nil)
        path = resolve_path(config_root)
        return legacy_load(config_root) unless File.file?(path)

        raw = YAML.safe_load_file(path, symbolize_names: false) || {}
        llm = raw["llm"] || raw
        normalize(llm)
      rescue StandardError
        empty_config
      end

      def save(data, config_root: nil)
        path = resolve_path(config_root)
        root = File.dirname(path)
        FileUtils.mkdir_p(root)
        payload = { "llm" => normalize(data) }
        File.write(path, YAML.dump(payload))
        payload["llm"]
      end

      def resolve_path(config_root = nil)
        root = config_root || ENV.fetch("ATLAS_CONFIG_ROOT", nil) || Dir.pwd
        candidate = File.join(root, "config/llm.yml")
        return candidate if File.file?(candidate)

        File.expand_path("../../../../../../config/llm.yml", __dir__)
      end

      def legacy_models_path(config_root = nil)
        root = config_root || ENV.fetch("ATLAS_CONFIG_ROOT", nil) || Dir.pwd
        File.join(root, "config/models.yml")
      end

      def normalize(llm)
        h = llm.is_a?(Hash) ? llm.transform_keys(&:to_s) : {}
        providers = (h["providers"] || {}).transform_keys(&:to_s)
        models = (h["models"] || {}).transform_keys(&:to_s)
        { "providers" => providers, "models" => models }
      end

      def empty_config
        { "providers" => {}, "models" => {} }
      end

      def legacy_load(config_root)
        legacy_path = legacy_models_path(config_root)
        return empty_config unless File.file?(legacy_path)

        migrate_legacy(YAML.safe_load_file(legacy_path) || {})
      end

      def migrate_legacy(raw)
        models_map = (raw["models"] || {}).transform_keys(&:to_s)
        providers = DEFAULT_PROVIDERS.dup
        models = {}

        models_map.each do |id, spec|
          h = spec.is_a?(Hash) ? spec.transform_keys(&:to_s) : {}
          model_name = h["model"].to_s
          next if model_name.empty?

          if h["base_url"].to_s.strip != ""
            provider_id = "custom-#{id}"
            providers[provider_id] = {
              "label" => h["label"] || id,
              "base_url" => h["base_url"],
              "api_key" => h["api_key"]
            }.compact
            models[id] = {
              "label" => h["label"] || id,
              "provider" => provider_id,
              "model" => model_name
            }
          else
            provider_id = h["provider"].to_s.strip
            provider_id = "openrouter" if provider_id.empty?
            models[id] = {
              "label" => h["label"] || id,
              "provider" => provider_id,
              "model" => model_name,
              "description" => h["description"]
            }.compact
          end
        end

        { "providers" => providers, "models" => models }
      end
    end
  end
end
