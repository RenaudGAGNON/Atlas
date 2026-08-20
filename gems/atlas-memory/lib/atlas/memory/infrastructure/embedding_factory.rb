# frozen_string_literal: true

module Atlas
  module Memory
    module EmbeddingFactory
      module_function

      def build(api_key: ENV.fetch("OPENAI_API_KEY", nil), transport: nil)
        if api_key.nil? || api_key.to_s.strip.empty?
          HashEmbedding.new
        else
          OpenaiEmbedding.new(api_key: api_key, transport: transport)
        end
      end
    end
  end
end
