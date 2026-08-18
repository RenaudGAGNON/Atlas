# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Runtime::RunTurn, :integration do
  let(:session_id) { SecureRandom.uuid }
  let(:tool_registry) { Atlas::Tools::Boot.default_registry }
  let(:provider) { Atlas::Runtime::MockProvider.new }
  let(:event_store) { instance_double(Atlas::Runtime::SequelEventStore, append: nil, publish_domain_event: nil) }
  let(:run_turn) do
    described_class.new(
      llm_provider: provider,
      tool_registry: tool_registry,
      event_store: event_store
    )
  end

  before do
    provider.register("developer") do |messages|
      if messages.any? { |m| m[:role] == :tool }
        { content: "Echo received.", tool_calls: [] }
      else
        {
          content: "",
          tool_calls: [
            { id: "call_echo", name: "echo", arguments: '{"message":"hi"}' }
          ]
        }
      end
    end
  end

  it "runs a full turn with a mock tool call round-trip" do
    tool_registry.with_context(Atlas::Tools::ExecutionContext.new) do
      result = run_turn.call(
        session_id: session_id,
        user_message: "say hi",
        system_role: "developer"
      )

      expect(result).to be_success
      payload = result.value!
      expect(payload[:assistant_message]).to eq("Echo received.")
      expect(payload[:tool_rounds]).to eq(1)
      expect(payload[:messages].last).to include(role: :assistant, content: "Echo received.")
      expect(event_store).to have_received(:append).at_least(:once)
    end
  end
end

RSpec.describe Atlas::Runtime::ExecuteTools do
  let(:registry) { Atlas::Tools::Boot.default_registry }

  it "executes tools sequentially preserving order" do
    calls = [
      { id: "c1", name: "echo", arguments: '{"message":"one"}' },
      { id: "c2", name: "echo", arguments: '{"message":"two"}' }
    ]

    registry.with_context(Atlas::Tools::ExecutionContext.new) do
      result = described_class.new.call(tool_calls: calls, tool_registry: registry)
      expect(result).to be_success
      messages = result.value!.map { |r| JSON.parse(r[:content], symbolize_names: true) }
      expect(messages.map { |m| m.dig(:details, :echoed) }).to eq(%w[one two])
    end
  end
end

RSpec.describe Atlas::Runtime::InterruptTurn do
  it "marks provider cancel and removes active turn" do
    provider = Atlas::Runtime::MockProvider.new
    registry = described_class.new
    turn = Atlas::Runtime::Turn.new(session_id: "s1", user_message: "hi")
    turn.request_id = "req-1"
    registry.register(turn.id, turn: turn, llm_provider: provider)

    result = registry.call(turn_id: turn.id)
    expect(result).to be_success
    expect(provider.cancelled_requests).to include("req-1")
  end

  it "cancels an in-flight MockProvider stream mid-delta" do
    started = Queue.new
    provider = Atlas::Runtime::MockProvider.new(delta_sleep: 0.05)
    provider.on_first_delta = -> { started << true }
    provider.register("developer") do
      {
        content: "abcdefghij",
        stream_deltas: Array.new(8) { |i| { type: :content, text: ("a".."j").to_a[i] } }
      }
    end

    interrupt = described_class.new
    event_store = instance_double(Atlas::Runtime::SequelEventStore, append: nil, publish_domain_event: nil)
    turn_id = nil
    run_turn = Atlas::Runtime::RunTurn.new(
      llm_provider: provider,
      tool_registry: Atlas::Tools::Boot.default_registry,
      event_store: event_store,
      interrupt_registry: interrupt,
      on_turn_registered: ->(id) { turn_id = id }
    )

    session_id = SecureRandom.uuid
    conversation = Atlas::Runtime::Conversation.new(session_id: session_id)
    result = nil
    worker = Thread.new do
      Thread.current.report_on_exception = false
      result = run_turn.call(
        session_id: session_id,
        user_message: "stream please",
        conversation: conversation,
        system_role: "developer"
      )
    end

    started.pop
    interrupt.call(turn_id: turn_id)
    expect(worker.join(2)).to be_truthy

    expect(result).to be_failure
    expect(result.failure).to eq(:interrupted)
    expect(provider.cancelled_requests).not_to be_empty
    expect(conversation.messages).not_to include(hash_including(role: :assistant))
  ensure
    worker&.kill if defined?(worker) && worker&.alive?
  end
end
