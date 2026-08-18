# frozen_string_literal: true

module Atlas
  module Router
    class FallbackChain
      include Atlas::Ports::LlmProvider

      MAX_ATTEMPTS = 3
      RETRYABLE = [429, 500, 502, 503, 504].freeze

      def initialize(primary:, fallbacks: [], logger: nil)
        @primary = primary
        @fallbacks = fallbacks
        @logger = logger || ->(_event, _data) {}
      end

      def complete(messages:, model:, tools: [], stream: false, &block)
        providers = ([@primary] + @fallbacks).take(MAX_ATTEMPTS)
        last_error = nil

        providers.each_with_index do |provider, index|
          return provider.complete(messages: messages, model: model, tools: tools, stream: stream, &block)
        rescue ProviderError => e
          last_error = e
          @logger.call(:provider_fallback, { from: index, status: e.status, message: e.message })
          next if retryable?(e.status) && index < providers.size - 1

          raise e
        end

        raise last_error if last_error
      end

      private

      def retryable?(status)
        RETRYABLE.include?(status.to_i)
      end

      class ProviderError < StandardError
        attr_reader :status

        def initialize(message, status: 500)
          super(message)
          @status = status
        end
      end
    end
  end
end
