# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Gateway::DiscordRenderer do
  subject(:renderer) { described_class.new }

  describe "#chunk_content" do
    it "returns a single chunk when under the limit" do
      expect(renderer.chunk_content("hello")).to eq(["hello"])
    end

    it "splits long content on paragraph boundaries" do
      first = ("a" * 1800)
      second = ("b" * 1800)
      text = "#{first}\n\n#{second}"

      chunks = renderer.chunk_content(text)

      expect(chunks).to eq([first, second])
      expect(chunks).to all(satisfy { |c| c.length <= described_class::CONTENT_LIMIT })
    end

    it "hard-splits when there are no soft breaks" do
      text = "x" * 4500
      chunks = renderer.chunk_content(text)

      expect(chunks.size).to eq(3)
      expect(chunks.map(&:length)).to eq([2000, 2000, 500])
    end
  end

  describe "#truncate_content" do
    it "leaves short content unchanged" do
      expect(renderer.truncate_content("ok")).to eq("ok")
    end

    it "truncates with an ellipsis when over the limit" do
      text = "y" * 2100
      truncated = renderer.truncate_content(text)

      expect(truncated.length).to eq(described_class::CONTENT_LIMIT)
      expect(truncated).to end_with("…")
    end
  end

  describe ".thread_title" do
    it "builds Discord thread titles within 100 chars" do
      expect(described_class.thread_title("short")).to eq("short")
      expect(described_class.thread_title("x" * 150).length).to eq(100)
      expect(described_class.thread_title("")).to eq("Atlas")
    end
  end
end

RSpec.describe Atlas::Gateway::DiscordAdapter do
  def discord_config
    Atlas::Gateway::ConfigLoader::DiscordConfig.new(
      token_env: "DISCORD_BOT_TOKEN",
      allowed_users: [],
      pairing_enabled: true,
      pairing_code: "TEST",
      worker_script: "gems/atlas-gateway/bin/discord_worker.rb",
      reply_in_threads: true
    )
  end

  let(:bridge) { instance_double(Atlas::Gateway::SubprocessBridge, send: true) }
  let(:adapter) { described_class.new(config: discord_config, bridge: bridge) }

  it "sends multiple protocol messages when content exceeds Discord limit" do
    long = "z" * 2500
    sent = []
    allow(bridge).to receive(:send) { |msg| sent << msg }

    adapter.send_message(channel_id: "chan-1", content: long)

    expect(sent.size).to eq(2)
    expect(sent.map(&:type)).to all(eq("send_message"))
    expect(sent.map { |m| m.payload[:content].length }).to all(be <= 2000)
  end

  it "replies in chunks and keeps the reference on the first chunk only" do
    long = ("word " * 500).strip
    sent = []
    allow(bridge).to receive(:send) { |msg| sent << msg }

    adapter.reply(channel_id: "chan-1", content: long, reference_message_id: "ref-9")

    expect(sent.size).to be >= 2
    expect(sent.first.payload[:reference_message_id]).to eq("ref-9")
    expect(sent.drop(1)).to all(satisfy { |m| m.payload[:reference_message_id].nil? })
  end

  it "truncates edit_message content to the Discord limit" do
    sent = []
    allow(bridge).to receive(:send) { |msg| sent << msg }

    adapter.edit_message(channel_id: "chan-1", message_id: "msg-1", content: "e" * 2500)

    expect(sent.size).to eq(1)
    expect(sent.first.payload[:content].length).to eq(2000)
  end

  it "starts a Discord thread and returns the thread id" do
    allow(bridge).to receive(:send) do |msg|
      expect(msg.type).to eq("start_thread")
      Thread.new do
        sleep 0.01
        adapter.send(:enqueue_inbound, Atlas::Gateway::ProtocolMessage.new(
          type: "thread_created",
          payload: {
            request_id: msg.payload[:request_id],
            discord_thread_id: "thread-99",
            name: "Hello world"
          }
        ))
      end
    end

    result = adapter.start_thread!(channel_id: "chan-1", message_id: "msg-1", name: "Hello world")
    expect(result[:discord_thread_id]).to eq("thread-99")
  end
end
