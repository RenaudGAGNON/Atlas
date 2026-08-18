# frozen_string_literal: true

require "spec_helper"
require "sequel"

RSpec.describe Atlas::Runtime::SequelEventStore do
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

  let(:store) { described_class.new(db) }

  it "appends transition events" do
    event = Atlas::Runtime::Events::StateTransitioned.new(
      session_id: "sess-1",
      turn_id: "turn-1",
      from_state: :idle,
      to_state: :assembling,
      trigger: :begin_turn
    )

    store.append(event)
    store.flush!

    rows = db[:runtime_events].all
    expect(rows.size).to eq(1)
    expect(rows.first[:kind]).to eq("StateTransitioned")
    expect(JSON.parse(rows.first[:payload], symbolize_names: true)[:from_state]).to eq("idle")
  end

  it "streams events for a session in order" do
    2.times do |index|
      store.append(
        Atlas::Runtime::Events::StateTransitioned.new(
          session_id: "sess-1",
          turn_id: "turn-#{index}",
          from_state: :idle,
          to_state: :assembling,
          trigger: :begin_turn
        )
      )
    end
    store.flush!

    expect(store.stream(session_id: "sess-1").map { |row| row[:turn_id] }).to eq(%w[turn-0 turn-1])
  end
end
