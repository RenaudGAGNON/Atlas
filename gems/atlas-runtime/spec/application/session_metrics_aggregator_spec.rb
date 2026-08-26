# frozen_string_literal: true

require "spec_helper"
require "sequel"

RSpec.describe Atlas::Runtime::SessionMetricsAggregator do
  let(:db) do
    Sequel.sqlite(":memory:").tap do |database|
      database.create_table(:runtime_events) do
        primary_key :id
        String :session_id, null: false
        String :turn_id, null: false
        String :kind, null: false, text: true
        String :payload, null: false, default: "{}"
        DateTime :occurred_at, null: false
      end
    end
  end
  let(:store) { Atlas::Runtime::SequelEventStore.new(db) }

  it "aggregates counts and tokens from spans" do
    store.append(
      Atlas::Runtime::Events::SpanRecorded.new(
        session_id: "s1", turn_id: "t1", kind: "llm_round",
        duration_ms: 10, tokens_est: 1000, tool_call_count: 2, model: "gpt-4o-mini"
      )
    )
    store.append(
      Atlas::Runtime::Events::SpanRecorded.new(
        session_id: "s1", turn_id: "t1", kind: "tool", duration_ms: 5
      )
    )
    store.append(
      Atlas::Runtime::Events::SpanRecorded.new(
        session_id: "s1", turn_id: "t1", kind: "agent", duration_ms: 20
      )
    )
    store.flush!

    result = described_class.new(event_store: store).call(session_id: "s1")
    expect(result).to be_success
    metrics = result.value!
    expect(metrics.counts_by_kind["llm_round"]).to eq(1)
    expect(metrics.llm_tokens_est).to eq(1000)
    expect(metrics.tool_deny_rate).to be > 0
  end

  it "computes tools_per_round mean/p95 and multi_tool_rounds from tool_round spans" do
    store.append(
      Atlas::Runtime::Events::SpanRecorded.new(
        session_id: "s2", turn_id: "t1", kind: "tool_round",
        duration_ms: 8, tool_call_count: 3, tool_names: %w[echo echo grep]
      )
    )
    store.append(
      Atlas::Runtime::Events::SpanRecorded.new(
        session_id: "s2", turn_id: "t2", kind: "tool_round",
        duration_ms: 4, tool_call_count: 1, tool_names: %w[echo]
      )
    )
    store.flush!

    result = described_class.new(event_store: store).call(session_id: "s2")
    expect(result).to be_success
    metrics = result.value!
    expect(metrics.tools_per_round_mean).to eq(2.0)
    expect(metrics.tools_per_round_max).to eq(3)
    expect(metrics.multi_tool_rounds).to eq(1)
  end
end
