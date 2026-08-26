# frozen_string_literal: true

module Atlas
  module Runtime
    class ProviderFactory
      OPENROUTER_DEFAULT_URL = "https://openrouter.ai/api/v1"

      def self.build(**opts)
        if openrouter_configured?
          build_openrouter(**opts)
        elsif openai_configured?
          build_openai(**opts)
        elsif dev_mock?
          MockProvider.new
        elsif require_llm?
          raise Atlas::Runtime::Error,
                "No LLM configured: set OPENROUTER_API_KEY or OPENAI_API_KEY (or ATLAS_DEV_MOCK=1)"
        else
          MockProvider.new
        end
      end

      def self.build_for_model(model, **opts)
        provider = build(**opts)
        ModelBoundProvider.new(provider: provider, model: model)
      end

      def self.build_openrouter(**opts)
        OpenaiProvider.new(
          api_key: ENV.fetch("OPENROUTER_API_KEY"),
          base_url: ENV.fetch("OPENROUTER_BASE_URL", OPENROUTER_DEFAULT_URL),
          extra_headers: openrouter_headers,
          **opts
        )
      end

      def self.build_openai(**opts)
        OpenaiProvider.new(
          api_key: ENV.fetch("OPENAI_API_KEY"),
          **opts
        )
      end

      def self.openrouter_configured?
        !ENV.fetch("OPENROUTER_API_KEY", "").strip.empty?
      end

      def self.openai_configured?(api_key = ENV.fetch("OPENAI_API_KEY", nil))
        !api_key.to_s.strip.empty?
      end

      def self.llm_configured?
        openrouter_configured? || openai_configured?
      end

      def self.dev_mock?
        ENV["ATLAS_DEV_MOCK"] == "1"
      end

      def self.require_llm?
        ENV["ATLAS_REQUIRE_LLM"] == "1"
      end

      def self.openrouter_headers
        headers = {}
        referer = ENV.fetch("OPENROUTER_HTTP_REFERER", ENV.fetch("HTTP_REFERER", nil))
        title = ENV.fetch("OPENROUTER_X_TITLE", "Atlas Agent OS")
        headers["HTTP-Referer"] = referer if referer && !referer.empty?
        headers["X-Title"] = title if title && !title.empty?
        headers
      end

      def self.active_stub_mode
        return :none if llm_configured?
        return :dev_mock if dev_mock?

        :mock_provider
      end

      # Wraps a provider with a fixed model for fallback chain entries.
      class ModelBoundProvider
        include Atlas::Ports::LlmProvider

        def initialize(provider:, model:)
          @provider = provider
          @model = model
        end

        def complete(messages:, model: nil, tools: [], stream: true, &block)
          @provider.complete(messages: messages, model: @model, tools: tools, stream: stream, &block)
        end

        def cancel(request_id: nil)
          @provider.cancel(request_id: request_id) if @provider.respond_to?(:cancel)
        end
      end
    end
  end
end
