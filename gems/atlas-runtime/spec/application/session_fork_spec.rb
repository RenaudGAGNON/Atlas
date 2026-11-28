# frozen_string_literal: true

require "spec_helper"
require "sequel"

RSpec.describe Atlas::Runtime::SessionRewind do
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
  let(:recorder) { Atlas::Runtime::SessionLogRecorder.new(event_store: store) }

  it "derives messages up to an event id" do
    recorder.append(session_id: "s1", turn_id: "t1", source: "user", payload: { content: "hello" })
    recorder.append(session_id: "s1", turn_id: "t1", source: "assistant", payload: { content: "hi" })
    store.flush!
    first_id = db[:runtime_events].order(:id).first[:id]

    result = described_class.new(event_store: store).call(session_id: "s1", to_event_id: first_id)
    expect(result).to be_success
    expect(result.value![:messages].size).to eq(1)
    expect(result.value![:messages].first[:content]).to eq("hello")
  end
end

RSpec.describe Atlas::Runtime::SessionFork do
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
  let(:recorder) { Atlas::Runtime::SessionLogRecorder.new(event_store: store) }

  it "copies log records into a new session" do
    recorder.append(session_id: "parent", turn_id: "t1", source: "user", payload: { content: "a" })
    recorder.append(session_id: "parent", turn_id: "t1", source: "assistant", payload: { content: "b" })
    store.flush!
    event_id = db[:runtime_events].order(:id).last[:id]

    result = described_class.new(event_store: store).call(from_session_id: "parent", from_event_id: event_id)
    expect(result).to be_success
    child = result.value![:session_id]
    expect(child).not_to eq("parent")
    rows = db[:runtime_events].where(session_id: child).all
    expect(rows.size).to eq(2)
  end
end

RSpec.describe Atlas::Types::SecretRef do
  it "never stringifies to a secret value" do
    ref = described_class.new(scope: "openai:chat")
    expect(ref.to_s).to eq("{{secret:openai:chat}}")
    expect(ref.secret_value?).to be(false)
    expect(described_class.parse_placeholder(ref.to_s).scope).to eq("openai:chat")
  end
end
