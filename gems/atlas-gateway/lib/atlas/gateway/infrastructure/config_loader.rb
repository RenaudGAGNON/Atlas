# frozen_string_literal: true

require "yaml"

module Atlas
  module Gateway
    class ConfigLoader
      DEFAULT_PATH = "config/gateway/discord.yml"

      SttConfig = Struct.new(
        :enabled,
        :provider,
        :api_key_env,
        :base_url,
        :model,
        :language,
        :max_bytes,
        :max_attachments,
        :cli_command,
        :onnx_file,
        :cache_dir,
        keyword_init: true
      )

      VisionConfig = Struct.new(
        :enabled,
        :provider,
        :api_key_env,
        :base_url,
        :model,
        :prompt,
        :max_tokens,
        :max_bytes,
        :max_attachments,
        keyword_init: true
      )

      DiscordConfig = Struct.new(
        :token_env,
        :allowed_users,
        :pairing_enabled,
        :pairing_code,
        :worker_script,
        :reply_in_threads,
        :stt,
        :vision,
        keyword_init: true
      )

      def initialize(config_root: nil, path: DEFAULT_PATH)
        @config_root = config_root || find_config_root
        @path = path
      end

      def load
        file = File.join(@config_root, @path)
        raise Error, "gateway config not found: #{file}" unless File.file?(file)

        raw = YAML.safe_load_file(file, permitted_classes: [Symbol])
        discord = raw.dig("gateway", "discord") || {}

        DiscordConfig.new(
          token_env: discord.fetch("token_env", "DISCORD_BOT_TOKEN"),
          allowed_users: Array(discord["allowed_users"]),
          pairing_enabled: discord.fetch("pairing_enabled", true),
          pairing_code: discord.fetch("pairing_code", "ATLAS-PAIR"),
          worker_script: discord.fetch("worker_script", "gems/atlas-gateway/bin/discord_worker.rb"),
          reply_in_threads: discord.fetch("reply_in_threads", true),
          stt: load_stt(discord["stt"] || {}),
          vision: load_vision(discord["vision"] || {})
        )
      end

      def self.template
        File.read(File.expand_path("../../../../config/gateway/discord.yml", __dir__))
      rescue Errno::ENOENT
        <<~YAML
          gateway:
            discord:
              token_env: DISCORD_BOT_TOKEN
              allowed_users: []
              pairing_enabled: true
              pairing_code: ATLAS-PAIR
              reply_in_threads: true
              worker_script: gems/atlas-gateway/bin/discord_worker.rb
              stt:
                enabled: false
                provider: openai
                api_key_env: OPENAI_API_KEY
                base_url: https://api.openai.com/v1
                model: whisper-1
              vision:
                enabled: false
                provider: openai
                api_key_env: OPENAI_API_KEY
                base_url: https://api.openai.com/v1
                model: gpt-4o-mini
        YAML
      end

      private

      def load_stt(raw)
        SttConfig.new(
          enabled: raw.fetch("enabled", false),
          provider: raw.fetch("provider", "openai"),
          api_key_env: raw.fetch("api_key_env", "OPENAI_API_KEY"),
          base_url: raw.fetch("base_url", "https://api.openai.com/v1"),
          model: raw.fetch("model", "whisper-1"),
          language: raw["language"],
          max_bytes: raw.fetch("max_bytes", 25 * 1024 * 1024),
          max_attachments: raw.fetch("max_attachments", 3),
          cli_command: begin
            cmd = Array(raw["cli_command"])
            cmd.empty? ? ["whisper-cli", "-m", "models/ggml-base.bin", "-f", "%{file}", "-nt"] : cmd
          end,
          onnx_file: raw.fetch("onnx_file", "onnx/model_quantized.onnx"),
          cache_dir: raw["cache_dir"]
        )
      end

      def load_vision(raw)
        VisionConfig.new(
          enabled: raw.fetch("enabled", false),
          provider: raw.fetch("provider", "openai"),
          api_key_env: raw.fetch("api_key_env", "OPENAI_API_KEY"),
          base_url: raw.fetch("base_url", "https://api.openai.com/v1"),
          model: raw.fetch("model", "gpt-4o-mini"),
          prompt: raw.fetch(
            "prompt",
            "Describe this image briefly for an AI assistant. Include any visible text (OCR)."
          ),
          max_tokens: raw.fetch("max_tokens", 500),
          max_bytes: raw.fetch("max_bytes", 10 * 1024 * 1024),
          max_attachments: raw.fetch("max_attachments", 3)
        )
      end

      def find_config_root
        dir = Dir.pwd
        5.times do
          return dir if File.directory?(File.join(dir, "config/gateway"))

          parent = File.dirname(dir)
          break if parent == dir

          dir = parent
        end
        Dir.pwd
      end
    end
  end
end
