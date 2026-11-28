# frozen_string_literal: true

require "spec_helper"
require "json"
require "net/http"

RSpec.describe Atlas::Gateway::AudioAttachment do
  it "detects Discord voice-message content types and extensions" do
    expect(described_class.audio?(filename: "voice-message.ogg", content_type: "audio/ogg")).to be(true)
    expect(described_class.audio?(filename: "note.mp3", content_type: nil)).to be(true)
    expect(described_class.audio?(filename: "readme.txt", content_type: "text/plain")).to be(false)
  end
end

RSpec.describe Atlas::Gateway::ResolveInboundAudio do
  let(:stt) do
    Class.new do
      include Atlas::Ports::SpeechToText

      def transcribe(audio:, filename:, content_type: nil, language: nil)
        "hello from #{filename} (#{audio.bytesize}b)"
      end
    end.new
  end
  let(:downloader) do
    ->(url:, max_bytes:) { "FAKE-AUDIO-#{url}" }
  end
  subject(:resolver) { described_class.new(stt: stt, downloader: downloader) }

  it "returns plain content when there are no audio attachments" do
    result = resolver.call(content: "hi", attachments: [])
    expect(result).to be_success
    expect(result.value!).to eq("hi")
  end

  it "transcribes audio-only messages" do
    result = resolver.call(
      content: "",
      attachments: [{ url: "https://cdn.example/a.ogg", filename: "voice.ogg", content_type: "audio/ogg" }]
    )
    expect(result).to be_success
    expect(result.value!).to include("hello from voice.ogg")
  end

  it "appends transcript under text captions" do
    result = resolver.call(
      content: "please handle this",
      attachments: [{ url: "https://cdn.example/a.ogg", filename: "a.ogg", content_type: "audio/ogg" }]
    )
    expect(result.value!).to include("please handle this")
    expect(result.value!).to include("[transcript]")
  end

  it "ignores non-audio attachments" do
    result = resolver.call(
      content: "pic",
      attachments: [{ url: "https://cdn.example/x.png", filename: "x.png", content_type: "image/png" }]
    )
    expect(result.value!).to eq("pic")
  end
end

RSpec.describe Atlas::Gateway::OpenaiWhisperStt do
  it "posts multipart transcriptions and returns text" do
    captured = nil
    fake_http = Module.new do
      define_singleton_method(:start) do |*_args, **_kwargs, &block|
        client = Object.new
        client.define_singleton_method(:request) do |req|
          captured = req
          response = Object.new
          response.define_singleton_method(:is_a?) { |klass| klass == Net::HTTPSuccess }
          response.define_singleton_method(:body) { { "text" => "bonjour atlas" }.to_json }
          response
        end
        block.call(client)
      end
    end

    stt = described_class.new(api_key: "sk-test", http: fake_http)
    text = stt.transcribe(audio: "ogg-bytes", filename: "voice.ogg", content_type: "audio/ogg")
    expect(text).to eq("bonjour atlas")
    expect(captured["Authorization"]).to eq("Bearer sk-test")
    expect(captured["Content-Type"]).to include("multipart/form-data")
    expect(captured.body).to include("ogg-bytes")
    expect(captured.body).to include("whisper-1")
  end
end

RSpec.describe Atlas::Gateway::StartGateway do
  let(:adapter) { Atlas::Gateway::FakeChannelAdapter.new }
  let(:received) { [] }
  let(:handle_message) do
    lambda do |user_id:, channel_id:, content:, **_|
      received << { user_id: user_id, channel_id: channel_id, content: content }
      Atlas::Types::ResultMixin.success(:ok)
    end
  end
  let(:handle_slash) { ->(**) { Atlas::Types::ResultMixin.success(:ok) } }
  let(:stt) do
    Class.new do
      include Atlas::Ports::SpeechToText
      def transcribe(**)
        "transcribed voice"
      end
    end.new
  end
  let(:inbound_audio) do
    Atlas::Gateway::ResolveInboundAudio.new(
      stt: stt,
      downloader: ->(**) { "bytes" }
    )
  end

  it "transcribes inbound audio before HandleMessage" do
    gateway = described_class.new(
      adapter: adapter,
      handle_message: handle_message,
      handle_slash_command: handle_slash,
      inbound_audio: inbound_audio
    )

    thread = Thread.new { gateway.call }
    sleep 0.05
    adapter.push_event(
      type: "message_received",
      payload: {
        user_id: "u1",
        channel_id: "c1",
        content: "",
        message_id: "m1",
        attachments: [{ url: "https://cdn.example/v.ogg", filename: "v.ogg", content_type: "audio/ogg" }]
      }
    )
    sleep 0.15
    gateway.stop!
    thread.join(2)

    expect(received.last[:content]).to eq("transcribed voice")
  end
end

RSpec.describe Atlas::Gateway::ConfigLoader do
  it "loads STT config from discord.yml" do
    config = described_class.new(config_root: File.expand_path("../../..", __dir__)).load
    expect(config.stt).not_to be_nil
    expect(config.stt.provider).to eq("onnx")
    expect(config.stt.model).to include("wav2vec2")
  end
end

RSpec.describe Atlas::Gateway::OnnxRuntimeStt do
  it "CTC-decodes logits into text" do
    stt = described_class.allocate
    stt.instance_variable_set(:@blank_id, 0)
    stt.instance_variable_set(:@id_to_token, {
                               0 => "<pad>",
                               4 => "h",
                               5 => "e",
                               6 => "l",
                               7 => "o",
                               8 => "|"
                             })
    frames = [
      [0.1, 0, 0, 0, 0.9, 0, 0, 0, 0], # h
      [0.1, 0, 0, 0, 0.9, 0, 0, 0, 0], # h (dup)
      [0.1, 0, 0, 0, 0, 0.9, 0, 0, 0], # e
      [0.9, 0, 0, 0, 0, 0, 0, 0, 0], # blank
      [0.1, 0, 0, 0, 0, 0, 0.9, 0, 0], # l
      [0.1, 0, 0, 0, 0, 0, 0.9, 0, 0], # l
      [0.1, 0, 0, 0, 0, 0, 0, 0.9, 0], # o
      [0.1, 0, 0, 0, 0, 0, 0, 0, 0.9] # |
    ]
    text = stt.send(:decode_ctc, frames)
    expect(text).to eq("helo")
  end

  it "is selected by SttFactory for provider onnx" do
    cfg = Atlas::Gateway::ConfigLoader::SttConfig.new(
      enabled: true,
      provider: "onnx",
      model: "Xenova/wav2vec2-base-960h",
      onnx_file: "onnx/model_quantized.onnx",
      api_key_env: "OPENAI_API_KEY",
      base_url: "https://api.openai.com/v1",
      language: nil,
      max_bytes: 1_000,
      max_attachments: 1,
      cli_command: [],
      cache_dir: nil
    )
    stt = Atlas::Gateway::SttFactory.build(Struct.new(:stt).new(cfg))
    expect(stt).to be_a(described_class)
  end
end
