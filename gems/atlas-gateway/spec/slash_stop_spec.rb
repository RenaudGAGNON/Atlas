# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Gateway::HandleSlashCommand do
  let(:adapter) { instance_double(Atlas::Gateway::DiscordAdapter, reply: nil) }
  let(:policy) { Atlas::Gateway::PairingPolicy.new(allowed_users: ["user-1"]) }
  let(:sessions) { Atlas::Gateway::SessionRegistry.new }
  let(:interrupt_turn) { instance_double(Atlas::Runtime::InterruptTurn) }

  subject(:handler) do
    described_class.new(
      adapter: adapter,
      pairing_policy: policy,
      session_registry: sessions,
      interrupt_turn: interrupt_turn
    )
  end

  it "calls InterruptTurn for /stop when a turn is active" do
    sessions.track_turn!(user_id: "user-1", turn_id: "turn-42")
    allow(interrupt_turn).to receive(:call).with(turn_id: "turn-42").and_return(
      Atlas::Types::ResultMixin.success(:interrupted)
    )

    result = handler.call(user_id: "user-1", channel_id: "ch-1", command: "stop")

    expect(result).to be_success
    expect(interrupt_turn).to have_received(:call).with(turn_id: "turn-42")
    expect(adapter).to have_received(:reply).with(
      hash_including(content: a_string_including("interrupted"))
    )
  end

  it "rejects unauthorized slash commands" do
    allow(interrupt_turn).to receive(:call)

    handler.call(user_id: "unknown", channel_id: "ch-1", command: "stop")

    expect(interrupt_turn).not_to have_received(:call) if interrupt_turn.respond_to?(:call)
    expect(adapter).to have_received(:reply).with(
      hash_including(content: a_string_including("not paired"))
    )
  end
end
