# frozen_string_literal: true

module Atlas
  module Gateway
    class SttFactory
      def self.build(config)
        stt = config.respond_to?(:stt) ? config.stt : nil
        return nil unless stt&.enabled

        case stt.provider.to_s
        when "openai", "whisper"
          api_key = ENV.fetch(stt.api_key_env, nil).to_s
          if api_key.empty?
            warn "[atlas-gateway] STT enabled (openai) but #{stt.api_key_env} is missing — audio ignored"
            return nil
          end

          OpenaiWhisperStt.new(
            api_key: api_key,
            base_url: stt.base_url,
            model: stt.model,
            language: stt.language
          )
        when "whisper_cli", "cli"
          WhisperCliStt.new(command: stt.cli_command)
        when "onnx", "onnxruntime"
          OnnxRuntimeStt.new(
            model_id: stt.model.to_s.empty? ? OnnxRuntimeStt::DEFAULT_MODEL_ID : stt.model,
            onnx_file: stt.onnx_file,
            cache_dir: stt.cache_dir,
            language: stt.language
          )
        else
          raise Error, "unknown STT provider: #{stt.provider}"
        end
      end
    end
  end
end
