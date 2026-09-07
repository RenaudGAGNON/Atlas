# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Gateway::PairingPolicy do
  let(:policy) do
    described_class.new(
      allowed_users: ["authorized-user"],
      pairing_enabled: true,
      pairing_code: "TEST-CODE"
    )
  end

  it "authorizes allowlisted users" do
    expect(policy.authorized?(user_id: "authorized-user")).to be(true)
    expect(policy.authorized?(user_id: "stranger")).to be(false)
  end

  it "returns pairing instructions for unknown users" do
    message = policy.rejection_message(user_id: "stranger")
    expect(message).to include("stranger")
    expect(message).to include("TEST-CODE")
    expect(message).to include("allowed_users")
  end

  it "authorizes a user in-memory when they send the pairing code" do
    expect(policy.try_pair(user_id: "stranger", content: "TEST-CODE")).to be(true)
    expect(policy.authorized?(user_id: "stranger")).to be(true)
  end

  it "does not pair on a regular message" do
    expect(policy.try_pair(user_id: "stranger", content: "hello")).to be(false)
    expect(policy.authorized?(user_id: "stranger")).to be(false)
  end
end

RSpec.describe Atlas::Gateway::HandleMessage do
  let(:adapter) { instance_double(Atlas::Gateway::DiscordAdapter, reply: nil, send_message: "msg-1", edit_message: nil) }
  let(:policy) { Atlas::Gateway::PairingPolicy.new(allowed_users: ["ok-user"], pairing_code: "PAIR-1") }
  let(:sessions) { Atlas::Gateway::SessionRegistry.new }
  let(:run_turn) do
    double(
      "RunTurn",
      call: Atlas::Types::ResultMixin.success({ turn_id: "t1", assistant_message: "hello" })
    )
  end
  let(:tool_registry) do
    double("ToolRegistry", llm_tools: [], shell_approval: Atlas::Tools::ShellApproval::AutoApprove.new,
                           capability_context: Atlas::Tools::CapabilityContext.cli).tap do |registry|
      allow(registry).to receive(:with_context).and_yield
      allow(registry).to receive(:with_capability_context).and_yield
    end
  end

  subject(:handler) do
    described_class.new(
      adapter: adapter,
      pairing_policy: policy,
      session_registry: sessions,
      run_turn: run_turn,
      tool_registry: tool_registry
    )
  end

  it "rejects unauthorized users with pairing instructions only" do
    result = handler.call(user_id: "bad-user", channel_id: "ch-1", content: "hello")

    expect(result).to be_success
    expect(result.value!).to eq(:rejected)
    expect(adapter).to have_received(:reply).with(
      hash_including(
        channel_id: "ch-1",
        content: a_string_including("PAIR-1")
      )
    )
    expect(run_turn).not_to have_received(:call)
  end

  it "pairs when an unknown user sends the pairing code and does not run a turn" do
    result = handler.call(user_id: "new-user", channel_id: "ch-1", content: "PAIR-1")

    expect(result).to be_success
    expect(result.value!).to eq(:paired)
    expect(policy.authorized?(user_id: "new-user")).to be(true)
    expect(adapter).to have_received(:reply).with(
      hash_including(content: a_string_including("allowed_users"))
    )
    expect(run_turn).not_to have_received(:call)
  end

  it "runs turn for authorized users" do
    handler.call(user_id: "ok-user", channel_id: "ch-1", content: "hello")

    expect(run_turn).to have_received(:call).with(
      hash_including(user_id: "ok-user", user_message: "hello")
    )
    expect(adapter).to have_received(:reply).with(
      hash_including(channel_id: "ch-1", content: "hello")
    )
  end
end

RSpec.describe Atlas::Gateway::HandleSlashCommand do
  let(:adapter) { instance_double(Atlas::Gateway::DiscordAdapter, reply: nil) }
  let(:policy) { Atlas::Gateway::PairingPolicy.new(allowed_users: ["ok-user"], pairing_code: "PAIR-1") }
  let(:sessions) { Atlas::Gateway::SessionRegistry.new }
  let(:interrupt) { double("InterruptTurn") }

  subject(:handler) do
    described_class.new(
      adapter: adapter,
      pairing_policy: policy,
      session_registry: sessions,
      interrupt_turn: interrupt
    )
  end

  it "binds /team to the service orchestrator" do
    result = handler.call(user_id: "ok-user", channel_id: "ch-1", command: "team", options: { "team" => "dev" })
    expect(result).to be_success
    owner = sessions.owner_for(user_id: "ok-user")
    expect(owner[:team]).to eq("dev")
    expect(owner[:role]).to eq("architect")
  end
end
