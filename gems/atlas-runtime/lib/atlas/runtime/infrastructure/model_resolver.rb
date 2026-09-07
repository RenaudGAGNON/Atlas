# frozen_string_literal: true

require "yaml"
require "fileutils"

module Atlas
  module Runtime
    # Resolves a model preset id (or raw model name) to provider + model string.
    class ModelResolver
      Resolved = Data.define(:id, :label, :model, :provider, :provider_id)

      def initialize(config_root: nil)
        @config_root = config_root
      end

      def config
        @config ||= LlmConfig.load(config_root: @config_root)
      end

      def reload!
        @config = nil
        self
      end

      def list
        providers = config["providers"] || {}
        (config["models"] || {}).map do |id, spec|
          serialize(id, spec, providers)
        end
      end

      def list_providers
        (config["providers"] || {}).map do |id, spec|
          serialize_provider(id, spec)
        end
      end

      def resolve(ref)
        key = ref.to_s.strip
        return default_resolution if key.empty?

        models = config["models"] || {}
        spec = models[key]
        return build_from_model(key, spec) if spec

        # Raw model name (openai/gpt-4o, gpt-4o-mini…) → default cloud provider.
        Resolved.new(
          id: nil,
          label: key,
          model: key,
          provider: default_cloud_provider,
          provider_id: nil
        )
      end

      def default_model_ref
        path = router_config_path
        return "auto" unless path && File.file?(path)

        raw = YAML.safe_load_file(path) || {}
        router = raw["router"] || raw
        ref = router["default_model"] || router[:default_model] || "auto"
        ref = "auto" if ref.to_s == "openrouter/auto" && (config["models"] || {})["auto"]
        ref.to_s
      rescue StandardError
        "auto"
      end

      private

      def router_config_path
        root = @config_root || ENV.fetch("ATLAS_CONFIG_ROOT", nil) || Dir.pwd
        candidate = File.join(root, "config/router.yml")
        return candidate if File.file?(candidate)

        LlmConfig.resolve_path(@config_root).sub(%r{llm\.yml\z}, "router.yml")
      end

      def default_resolution
        resolve(default_model_ref)
      end

      def serialize(id, spec, providers)
        h = spec.is_a?(Hash) ? spec.transform_keys(&:to_s) : {}
        provider_id = h["provider"].to_s
        provider = providers[provider_id] || {}
        {
          id: id,
          label: h["label"] || id,
          provider: provider_id,
          provider_label: provider["label"] || provider_id,
          model: h["model"],
          description: h["description"],
          base_url: provider["base_url"]
        }.compact
      end

      def serialize_provider(id, spec)
        h = spec.is_a?(Hash) ? spec.transform_keys(&:to_s) : {}
        api_key_env = h["api_key_env"].to_s
        api_key = h["api_key"].to_s
        {
          id: id,
          label: h["label"] || id,
          base_url: h["base_url"],
          api_key_env: api_key_env.empty? ? nil : api_key_env,
          api_key: api_key.empty? ? nil : api_key,
          api_key_configured: api_key_configured?(h)
        }.compact
      end

      def api_key_configured?(spec)
        return true unless spec["api_key"].to_s.strip.empty?

        env_name = spec["api_key_env"].to_s.strip
        return !ENV.fetch(env_name, "").strip.empty? unless env_name.empty?

        true
      end

      def build_from_model(id, spec)
        h = spec.is_a?(Hash) ? spec.transform_keys(&:to_s) : {}
        model = h["model"].to_s
        provider_id = h["provider"].to_s
        raise Error, "model required for #{id}" if model.empty?
        raise Error, "provider required for #{id}" if provider_id.empty?

        Resolved.new(
          id: id,
          label: h["label"] || id,
          model: model,
          provider: build_provider(provider_id),
          provider_id: provider_id
        )
      end

      def build_provider(provider_id)
        providers = config["providers"] || {}
        spec = providers[provider_id.to_s]
        raise Error, "unknown LLM provider #{provider_id}" unless spec

        h = spec.transform_keys(&:to_s)
        base_url = h["base_url"].to_s.strip
        raise Error, "base_url required for provider #{provider_id}" if base_url.empty?

        api_key = resolve_api_key(h)
        extra_headers = openrouter_headers?(provider_id, base_url) ? ProviderFactory.openrouter_headers : {}

        OpenaiProvider.new(
          api_key: api_key,
          base_url: base_url,
          extra_headers: extra_headers
        )
      end

      def resolve_api_key(spec)
        inline = spec["api_key"].to_s.strip
        return inline unless inline.empty?

        env_name = spec["api_key_env"].to_s.strip
        return ENV.fetch(env_name, "") unless env_name.empty?

        local_api_key
      end

      def openrouter_headers?(provider_id, base_url)
        provider_id.to_s == "openrouter" || base_url.include?("openrouter.ai")
      end

      def default_cloud_provider
        ProviderFactory.build
      end

      def local_api_key
        ENV.fetch("ATLAS_LOCAL_LLM_API_KEY", "local")
      end
    end
  end
end
