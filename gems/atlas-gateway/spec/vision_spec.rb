# frozen_string_literal: true

require "spec_helper"
require "json"
require "net/http"

RSpec.describe Atlas::Gateway::ImageAttachment do
  it "detects Discord image content types and extensions" do
    expect(described_class.image?(filename: "shot.png", content_type: "image/png")).to be(true)
    expect(described_class.image?(filename: "photo.JPG", content_type: nil)).to be(true)
    expect(described_class.image?(filename: "voice.ogg", content_type: "audio/ogg")).to be(false)
  end
end

RSpec.describe Atlas::Gateway::ResolveInboundImage do
  let(:vision) do
    Class.new do
      include Atlas::Ports::VisionLanguage

      def describe(image:, filename:, content_type: nil, prompt: nil)
        "caption for #{filename} (#{image.bytesize}b)"
      end
    end.new
  end
  let(:downloader) do
    ->(url:, max_bytes:) { "FAKE-IMAGE-#{url}" }
  end
  subject(:resolver) { described_class.new(vision: vision, downloader: downloader) }

  it "returns plain content when there are no image attachments" do
    result = resolver.call(content: "hi", attachments: [])
    expect(result).to be_success
    expect(result.value!).to eq("hi")
  end

  it "describes image-only messages" do
    result = resolver.call(
      content: "",
      attachments: [{ url: "https://cdn.example/a.png", filename: "shot.png", content_type: "image/png" }]
    )
    expect(result).to be_success
    expect(result.value!).to include("caption for shot.png")
  end

  it "appends image caption under text captions" do
    result = resolver.call(
      content: "what is this?",
      attachments: [{ url: "https://cdn.example/a.png", filename: "a.png", content_type: "image/png" }]
    )
    expect(result.value!).to include("what is this?")
    expect(result.value!).to include("[image]")
  end

  it "ignores non-image attachments" do
    result = resolver.call(
      content: "voice",
      attachments: [{ url: "https://cdn.example/a.ogg", filename: "a.ogg", content_type: "audio/ogg" }]
    )
    expect(result.value!).to eq("voice")
  end
end

RSpec.describe Atlas::Gateway::OpenaiChatVision do
  it "posts chat completions with a data-url image and returns text" do
    captured = nil
    fake_http = Module.new do
      define_singleton_method(:start) do |*_args, **_kwargs, &block|
        client = Object.new
        client.define_singleton_method(:request) do |req|
          captured = req
          response = Object.new
          response.define_singleton_method(:is_a?) { |klass| klass == Net::HTTPSuccess }
          response.define_singleton_method(:body) do
            { "choices" => [{ "message" => { "content" => "a red square" } }] }.to_json
          end
          response
        end
        block.call(client)
      end
    end

    vision = described_class.new(api_key: "sk-test", http: fake_http)
    text = vision.describe(image: "png-bytes", filename: "shot.png", content_type: "image/png")
    expect(text).to eq("a red square")
    expect(captured["Authorization"]).to eq("Bearer sk-test")
    expect(captured["Content-Type"]).to eq("application/json")
    body = JSON.parse(captured.body)
    expect(body["model"]).to eq("gpt-4o-mini")
    content = body.dig("messages", 0, "content")
    expect(content[1]["image_url"]["url"]).to start_with("data:image/png;base64,")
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
  let(:vision) do
    Class.new do
      include Atlas::Ports::VisionLanguage
      def describe(**)
        "described image"
      end
    end.new
  end
  let(:inbound_image) do
    Atlas::Gateway::ResolveInboundImage.new(
      vision: vision,
      downloader: ->(**) { "bytes" }
    )
  end

  it "describes inbound images before HandleMessage" do
    gateway = described_class.new(
      adapter: adapter,
      handle_message: handle_message,
      handle_slash_command: handle_slash,
      inbound_image: inbound_image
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
        attachments: [{ url: "https://cdn.example/v.png", filename: "v.png", content_type: "image/png" }]
      }
    )
    sleep 0.15
    gateway.stop!
    thread.join(2)

    expect(received.last[:content]).to eq("described image")
  end
end

RSpec.describe Atlas::Gateway::ConfigLoader do
  it "loads vision config from discord.yml" do
    config = described_class.new(config_root: File.expand_path("../../..", __dir__)).load
    expect(config.vision).not_to be_nil
    expect(config.vision.provider).to eq("openai")
    expect(config.vision.model).to eq("gpt-4o-mini")
    expect(config.vision.enabled).to be(false)
  end
end

RSpec.describe Atlas::Gateway::VisionFactory do
  it "builds OpenaiChatVision for provider openai when key present" do
    cfg = Atlas::Gateway::ConfigLoader::VisionConfig.new(
      enabled: true,
      provider: "openai",
      api_key_env: "ATLAS_TEST_VISION_KEY",
      base_url: "https://api.openai.com/v1",
      model: "gpt-4o-mini",
      prompt: "describe",
      max_tokens: 100,
      max_bytes: 1_000,
      max_attachments: 1
    )
    ENV["ATLAS_TEST_VISION_KEY"] = "sk-test"
    vision = described_class.build(Struct.new(:vision).new(cfg))
    expect(vision).to be_a(Atlas::Gateway::OpenaiChatVision)
  ensure
    ENV.delete("ATLAS_TEST_VISION_KEY")
  end

  it "returns nil when vision disabled" do
    cfg = Atlas::Gateway::ConfigLoader::VisionConfig.new(
      enabled: false,
      provider: "openai",
      api_key_env: "OPENAI_API_KEY",
      base_url: "https://api.openai.com/v1",
      model: "gpt-4o-mini",
      prompt: "describe",
      max_tokens: 100,
      max_bytes: 1_000,
      max_attachments: 1
    )
    expect(described_class.build(Struct.new(:vision).new(cfg))).to be_nil
  end
end
