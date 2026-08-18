# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Gateway::JsonLineProtocol do
  it "encodes and decodes protocol messages" do
    message = Atlas::Gateway::ProtocolMessage.new(
      type: "message_received",
      payload: { user_id: "1", channel_id: "2", content: "hi" }
    )

    line = described_class.encode(message)
    decoded = described_class.decode(line)

    expect(decoded.type).to eq("message_received")
    expect(decoded.payload[:user_id]).to eq("1")
    expect(decoded.payload[:content]).to eq("hi")
  end

  it "raises on invalid JSON" do
    expect { described_class.decode("not-json") }.to raise_error(Atlas::Gateway::Error, /invalid protocol/)
  end
end

RSpec.describe Atlas::Gateway::ProtocolMessage do
  it "classifies inbound and outbound types" do
    inbound = described_class.new(type: "slash_command", payload: { command: "stop" })
    outbound = described_class.new(type: "send_message", payload: { content: "ok" })

    expect(inbound.inbound?).to be(true)
    expect(outbound.outbound?).to be(true)
  end
end
