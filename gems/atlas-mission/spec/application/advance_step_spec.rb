# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Mission::AdvanceStep do
  include_context "mission database"

  it "transitions step from pending to running" do
    mission = Atlas::Mission::StartMission.new(db).call(
      path: File.expand_path("../../../../examples/missions/oauth.yml", __dir__)
    ).value!

    result = described_class.new(db).call(mission_id: mission.id, step_id: "architect_design")
    expect(result).to be_success
    expect(result.value!.running?).to be true
  end
end
