# frozen_string_literal: true

require "spec_helper"
require "sequel"
require "json"

RSpec.describe Atlas::Runtime::TraceSession do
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

  it "reads span fields from runtime_events" do
    Atlas::Runtime::SpanContext.with_child(kind: "turn", session_id: "sess-1", role: "developer") do
      store.append(
        Atlas::Runtime::Events::StateTransitioned.new(
          session_id: "sess-1",
          turn_id: "turn-1",
          from_state: :idle,
          to_state: :assembling,
          trigger: :begin_turn
        )
      )
    end
    store.flush!

    result = described_class.new(event_store: store).call(session_id: "sess-1")
    expect(result).to be_success
    span = result.value![:spans].first
    expect(span[:role]).to eq("developer")
    expect(span[:trace_id]).to eq("sess-1")
  end

  it "filters by span kind from payload" do
    store.append(
      Atlas::Runtime::Events::SpanRecorded.new(
        session_id: "sess-2",
        turn_id: "t1",
        kind: "llm_round",
        duration_ms: 12,
        trace_id: "sess-2",
        span_id: "s1",
        parent_span_id: nil,
        team: nil,
        role: "developer"
      )
    )
    store.append(
      Atlas::Runtime::Events::SpanRecorded.new(
        session_id: "sess-2",
        turn_id: "t1",
        kind: "tool",
        duration_ms: 3,
        trace_id: "sess-2",
        span_id: "s2",
        parent_span_id: "s1",
        team: nil,
        role: "developer"
      )
    )
    store.flush!

    result = described_class.new(event_store: store).call(session_id: "sess-2", kind: "llm_round")
    expect(result).to be_success
    spans = result.value![:spans]
    expect(spans.length).to eq(1)
    expect(spans.first[:kind]).to eq("llm_round")
  end
end
