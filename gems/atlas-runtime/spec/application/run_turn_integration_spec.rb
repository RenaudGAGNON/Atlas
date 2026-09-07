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

  it "executes multiple tool_calls in one llm_round with a shared tool_round parent" do
    recorded = []
    allow(event_store).to receive(:append) { |event| recorded << event }

    provider.register("developer") do |messages|
      if messages.any? { |m| m[:role] == :tool }
        { content: "done multi", tool_calls: [] }
      else
        {
          content: "",
          tool_calls: [
            { id: "c1", name: "echo", arguments: '{"message":"one"}' },
            { id: "c2", name: "echo", arguments: '{"message":"two"}' }
          ]
        }
      end
    end

    tool_registry.with_context(Atlas::Tools::ExecutionContext.new) do
      result = run_turn.call(
        session_id: session_id,
        user_message: "echo twice",
        system_role: "developer"
      )
      expect(result).to be_success
      expect(result.value![:tool_rounds]).to eq(1)
      expect(result.value![:assistant_message]).to eq("done multi")
    end

    spans = recorded.select { |e| e.is_a?(Atlas::Runtime::Events::SpanRecorded) }
    llm = spans.find { |s| s.kind == "llm_round" && s.tool_call_count.to_i == 2 }
    round = spans.find { |s| s.kind == "tool_round" }
    tools = spans.select { |s| s.kind == "tool" }

    expect(llm).not_to be_nil
    expect(round).not_to be_nil
    expect(round.tool_call_count).to eq(2)
    expect(round.tool_names).to eq(%w[echo echo])
    expect(tools.length).to eq(2)
    expect(tools.map(&:parent_span_id).uniq).to eq([round.span_id])
  end

  it "fails when max_tool_rounds is exceeded" do
    provider.register("developer") do
      {
        content: "",
        tool_calls: [{ id: "c1", name: "echo", arguments: '{"message":"loop"}' }]
      }
    end

    limited = described_class.new(
      llm_provider: provider,
      tool_registry: tool_registry,
      event_store: event_store,
      max_tool_rounds: 2
    )

    tool_registry.with_context(Atlas::Tools::ExecutionContext.new) do
      result = limited.call(
        session_id: session_id,
        user_message: "loop forever",
        system_role: "developer"
      )
      expect(result).to be_failure
      expect(result.failure).to be_a(Atlas::Types::ValidationError)
      expect(result.failure.message).to eq("max tool rounds exceeded")
    end
  end

  it "reads tools.max_rounds from atlas.yml when not overridden" do
    allow(Atlas::Runtime::ToolsConfig).to receive(:load).and_return({ max_rounds: 40 })
    instance = described_class.new(
      llm_provider: provider,
      tool_registry: tool_registry,
      event_store: event_store
    )
    expect(instance.instance_variable_get(:@max_tool_rounds)).to eq(40)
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

  it "respects ATLAS_TOOLS_CONCURRENCY override" do
    exe = described_class.new(concurrency: 2)
    expect(exe.concurrency).to eq(2)
  end

  it "forces sequential when policy denies parallel for shell:exec" do
    gate = Atlas::Tools::PolicyGate.new
    allow(gate).to receive(:parallel_allowed?).and_return(false)
    exe = described_class.new(policy_gate: gate, concurrency: 5)
    calls = [
      { id: "c1", name: "echo", arguments: '{"message":"one"}' },
      { id: "c2", name: "echo", arguments: '{"message":"two"}' }
    ]

    registry.with_context(Atlas::Tools::ExecutionContext.new) do
      result = exe.call(tool_calls: calls, tool_registry: registry)
      expect(result).to be_success
      expect(result.value!.map { |r| r[:name] }).to eq(%w[echo echo])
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
