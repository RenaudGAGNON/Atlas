# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Mission::UpdateBlackboard do
  include_context "mission database"

  let(:blackboard) { Atlas::Mission::SequelBlackboardStore.new(db) }
  let(:mission_id) { "mission-1" }

  before do
    db[:missions].insert(
      id: mission_id,
      team_id: "dev",
      workflow_id: nil,
      objective: "test",
      status: "running",
      constraints: "{}",
      inputs: "{}",
      created_at: Time.now.utc,
      updated_at: Time.now.utc
    )
  end

  it "writes and reads with optimistic locking" do
    use_case = described_class.new(blackboard_store: blackboard)

    first = use_case.call(
      mission_id: mission_id,
      section: "decisions",
      key: "architecture",
      value: { pattern: "oauth2" }
    )
    expect(first).to be_success
    expect(first.value!.version).to eq(1)

    second = use_case.call(
      mission_id: mission_id,
      section: "decisions",
      key: "architecture",
      value: { pattern: "oauth2", provider: "google" },
      expected_version: 1
    )
    expect(second).to be_success
    expect(second.value!.version).to eq(2)
  end

  it "returns failure on version conflict" do
    use_case = described_class.new(blackboard_store: blackboard)
    use_case.call(
      mission_id: mission_id,
      section: "artifacts",
      key: "code",
      value: { file: "auth.rb" }
    )

    conflict = use_case.call(
      mission_id: mission_id,
      section: "artifacts",
      key: "code",
      value: { file: "auth_v2.rb" },
      expected_version: 99
    )

    expect(conflict).to be_failure
    expect(conflict.failure).to be_a(Atlas::Mission::ConflictError)
  end
end
