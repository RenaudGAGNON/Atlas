# frozen_string_literal: true

require "json"
require "fileutils"
require "open3"
require "tmpdir"
require "net/http"
require "uri"

module Atlas
  module Gateway
    # Local STT via the onnxruntime Ruby gem (ankane/onnxruntime-ruby).
    #
    # Default model: Xenova/wav2vec2-base-960h (CTC, English). Whisper ASR is still
    # Todo upstream in Informers; this CTC path is the working ONNX STT today.
    #
    # Requires: gem "onnxruntime", system ffmpeg.
    class OnnxRuntimeStt
      include Atlas::Ports::SpeechToText

      DEFAULT_MODEL_ID = "Xenova/wav2vec2-base-960h"
      DEFAULT_ONNX_FILE = "onnx/model_quantized.onnx"
      HF_BASE = "https://huggingface.co"

      def initialize(
        model_id: DEFAULT_MODEL_ID,
        onnx_file: DEFAULT_ONNX_FILE,
        cache_dir: nil,
        language: nil,
        model: nil
      )
        require_onnxruntime!
        @model_id = (model_id || model || DEFAULT_MODEL_ID).to_s
        @onnx_file = onnx_file.to_s
        @cache_dir = cache_dir || File.expand_path("~/.cache/atlas/onnx/#{@model_id}")
        @language = language
        @session = nil
        @id_to_token = nil
        @blank_id = 0
      end

      def transcribe(audio:, filename:, content_type: nil, language: nil)
        ensure_assets!
        pcm = decode_pcm16k(audio, filename)
        raise Error, "empty audio after decode" if pcm.empty?

        logits = run_model(pcm)
        decode_ctc(logits).strip
      end

      private

      def require_onnxruntime!
        require "onnxruntime"
      rescue LoadError
        raise Error, 'STT provider "onnx" requires gem "onnxruntime" (https://github.com/ankane/onnxruntime-ruby)'
      end

      def ensure_assets!
        FileUtils.mkdir_p(@cache_dir)
        vocab_path = File.join(@cache_dir, "vocab.json")
        model_path = File.join(@cache_dir, File.basename(@onnx_file))

        download_hf("#{@model_id}/resolve/main/vocab.json", vocab_path) unless File.file?(vocab_path)
        download_hf("#{@model_id}/resolve/main/#{@onnx_file}", model_path) unless File.file?(model_path)

        load_vocab!(vocab_path) if @id_to_token.nil?
        @session ||= OnnxRuntime::Model.new(model_path)
      end

      def load_vocab!(path)
        vocab = JSON.parse(File.read(path))
        @blank_id = (vocab["<pad>"] || vocab["|"] || 0).to_i
        @id_to_token = vocab.each_with_object({}) { |(token, id), acc| acc[id.to_i] = token.to_s }
      end

      def download_hf(repo_path, dest)
        url = "#{HF_BASE}/#{repo_path}"
        tmp = "#{dest}.partial"
        follow = url
        5.times do
          uri = URI.parse(follow)
          Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 15, read_timeout: 300) do |http|
            response = http.request(Net::HTTP::Get.new(uri))
            if response.is_a?(Net::HTTPRedirection)
              loc = response["location"].to_s
              follow = loc.start_with?("http") ? loc : URI.join("#{uri.scheme}://#{uri.host}", loc).to_s
              next
            end
            unless response.is_a?(Net::HTTPSuccess)
              raise Error, "ONNX model download failed (HTTP #{response.code}) #{url}"
            end

            File.binwrite(tmp, response.body)
            FileUtils.mv(tmp, dest)
            return
          end
        end
        raise Error, "ONNX model download exceeded redirects: #{url}"
      ensure
        FileUtils.rm_f(tmp) if tmp && File.file?(tmp)
      end

      def decode_pcm16k(audio, filename)
        ensure_ffmpeg!
        Dir.mktmpdir("atlas-onnx-stt-") do |dir|
          src = File.join(dir, safe_name(filename))
          File.binwrite(src, audio)
          cmd = [
            "ffmpeg", "-nostdin", "-hide_banner", "-loglevel", "error",
            "-i", src,
            "-f", "f32le", "-acodec", "pcm_f32le",
            "-ar", "16000", "-ac", "1",
            "pipe:1"
          ]
          stdout, stderr, status = Open3.capture3(*cmd)
          unless status.success?
            raise Error, "ffmpeg decode failed: #{stderr.to_s[0, 240]}"
          end

          stdout.unpack("e*")
        end
      end

      def ensure_ffmpeg!
        return if system("ffmpeg", "-version", out: File::NULL, err: File::NULL)

        raise Error, "STT provider \"onnx\" requires ffmpeg on PATH"
      end

      def safe_name(filename)
        name = File.basename(filename.to_s)
        name = "audio.ogg" if name.empty? || name == "." || name == ".."
        name.gsub(/[^\w.\-]+/, "_")
      end

      def run_model(pcm)
        input_name = session_input_name
        out = @session.predict({ input_name => [pcm] })
        logits = out["logits"] || out[:logits] || out.values.first
        raise Error, "ONNX model returned no logits" if logits.nil?

        # [batch, time, vocab] → time frames
        batch = logits[0]
        raise Error, "unexpected logits shape" unless batch.is_a?(Array)

        batch
      end

      def session_input_name
        input = @session.inputs.first
        input.is_a?(Hash) ? input[:name] || input["name"] : input.name
      end

      def decode_ctc(frames)
        prev = nil
        tokens = []
        frames.each do |row|
          id = argmax(row)
          next if id == @blank_id || id == prev

          token = @id_to_token[id]
          prev = id
          next if token.nil? || special_token?(token)

          tokens << (token == "|" ? " " : token)
        end
        tokens.join.gsub(/\s+/, " ").strip
      end

      def argmax(row)
        best_i = 0
        best_v = row[0].to_f
        row.each_with_index do |v, i|
          f = v.to_f
          if f > best_v
            best_v = f
            best_i = i
          end
        end
        best_i
      end

      def special_token?(token)
        token.start_with?("<") && token.end_with?(">")
      end
    end
  end
end
