# frozen_string_literal: true

module Atlas
  module Gateway
    class VisionFactory
      def self.build(config)
        vision = config.respond_to?(:vision) ? config.vision : nil
        return nil unless vision&.enabled

        case vision.provider.to_s
        when "openai", "openrouter", "chat"
          api_key = ENV.fetch(vision.api_key_env, nil).to_s
          if api_key.empty?
            warn "[atlas-gateway] vision enabled (#{vision.provider}) but #{vision.api_key_env} is missing — images ignored"
            return nil
          end

          OpenaiChatVision.new(
            api_key: api_key,
            base_url: vision.base_url,
            model: vision.model,
            prompt: vision.prompt,
            max_tokens: vision.max_tokens
          )
        else
          raise Error, "unknown vision provider: #{vision.provider}"
        end
      end
    end
  end
end
