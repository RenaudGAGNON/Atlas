# frozen_string_literal: true

module Atlas
  module Runtime
    class ProviderFactory
      def self.build(api_key: ENV.fetch("OPENAI_API_KEY", nil), **openai_opts)
        if openai_configured?(api_key)
          OpenaiProvider.new(api_key: api_key, **openai_opts)
        else
          MockProvider.new
        end
      end

      def self.openai_configured?(api_key = ENV.fetch("OPENAI_API_KEY", nil))
        !api_key.to_s.strip.empty?
      end
    end
  end
end
