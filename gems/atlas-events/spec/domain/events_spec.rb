# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Events::Base do
  it "assigns occurred_at by default" do
    event = Class.new(described_class).new
    expect(event.occurred_at).to be_a(Time)
  end
end

RSpec.describe Atlas::Events::TurnCompleted do
  subject(:event) do
    described_class.new(
      session_id: "sess-1",
      turn_number: 3,
      summary: "done"
    )
  end

  it "serializes to JSON and roundtrips" do
    json = event.to_json
    restored = described_class.from_json(json)

    expect(restored.session_id).to eq("sess-1")
    expect(restored.turn_number).to eq(3)
    expect(restored.summary).to eq("done")
    expect(restored.occurred_at).to be_within(0.001).of(event.occurred_at)
  end
end

RSpec.describe Atlas::Events::TaskFailed do
  it "roundtrips via JSON" do
    event = described_class.new(
      mission_id: "m-1",
      task_id: "t-1",
      error_message: "boom",
      retryable: true
    )

    restored = described_class.from_json(event.to_json)
    expect(restored.error_message).to eq("boom")
    expect(restored.retryable).to be(true)
  end
end

RSpec.describe Atlas::Events::CheckpointCreated do
  it "roundtrips via JSON" do
    event = described_class.new(mission_id: "m-1", checkpoint_id: "cp-1", label: "pre-deploy")
    restored = described_class.from_json(event.to_json)
    expect(restored.label).to eq("pre-deploy")
  end
end

RSpec.describe Atlas::Events::MemoryRetained do
  it "roundtrips via JSON" do
    event = described_class.new(scope: :mission, cognitive_type: :fact, content_preview: "hello")
    restored = described_class.from_json(event.to_json)
    expect(restored.scope).to eq(:mission)
  end
end

RSpec.describe Atlas::Events::ToolExecuted do
  it "roundtrips via JSON" do
    event = described_class.new(tool_name: "grep", success: true, duration_ms: 42)
    restored = described_class.from_json(event.to_json)
    expect(restored.duration_ms).to eq(42)
  end
end
