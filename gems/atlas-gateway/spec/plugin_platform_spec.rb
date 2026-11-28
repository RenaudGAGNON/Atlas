# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Gateway::FakeChannelAdapter do
  subject(:adapter) { described_class.new }

  it "implements ChannelAdapter and queues events" do
    expect(adapter).to be_a(Atlas::Ports::ChannelAdapter)
    adapter.start
    adapter.push_event(type: "ready", payload: {})
    event = adapter.read_event(timeout: 0.1)
    expect(event.type).to eq("ready")
    adapter.stop
    expect(adapter.started).to be(true)
    expect(adapter.stopped).to be(true)
  end
end

RSpec.describe Atlas::Gateway::StartGateway do
  let(:adapter) { Atlas::Gateway::FakeChannelAdapter.new }
  let(:handle_message) do
    lambda do |user_id:, channel_id:, content:, message_id: nil, **_|
      adapter.reply(channel_id: channel_id, content: "echo:#{content}", reference_message_id: message_id)
      Atlas::Types::ResultMixin.success(:ok)
    end
  end
  let(:handle_slash) do
    lambda do |**|
      Atlas::Types::ResultMixin.success(:ok)
    end
  end

  it "dispatches message_received without Discord" do
    gateway = described_class.new(
      adapter: adapter,
      handle_message: handle_message,
      handle_slash_command: handle_slash
    )

    thread = Thread.new { gateway.call }
    sleep 0.05
    adapter.push_event(
      type: "message_received",
      payload: { user_id: "u1", channel_id: "c1", content: "hi", message_id: "m1" }
    )
    sleep 0.1
    gateway.stop!
    thread.join(2)

    expect(adapter.replies.last[:content]).to eq("echo:hi")
  end
end

RSpec.describe Atlas::Gateway::PairingPolicy do
  it "includes ChannelAuth" do
    policy = described_class.new(allowed_users: ["a"])
    expect(policy).to be_a(Atlas::Ports::ChannelAuth)
    expect(policy.authorized?(user_id: "a", channel_id: "c", surface: :gateway)).to be(true)
  end
end
