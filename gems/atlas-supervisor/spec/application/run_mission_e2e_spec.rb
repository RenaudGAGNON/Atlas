# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Supervisor::RunMission do
  include_context "mission database"

  let(:config_root) { File.expand_path("../../../..", __dir__) }
  let(:team_registry) { Atlas::Team::TeamRegistry.new(config_root: config_root) }
  let(:mission_path) { File.join(config_root, "examples/missions/oauth.yml") }

  it "auto-advances oauth BMAD mission with reviewer reject then success" do
    supervisor = described_class.new(db, team_registry: team_registry)
    result = supervisor.call(mission_path: mission_path)

    expect(result).to be_success
    mission = result.value![:mission]
    expect(mission.status).to eq(Atlas::Mission::MissionStatus::COMPLETED)

    dev = mission.step_run("developer_impl")
    reviewer = mission.step_run("reviewer_critique")
    expect(dev.done?).to be(true)
    expect(reviewer.done?).to be(true)
    expect(dev.attempt).to eq(0)

    blackboard = Atlas::Mission::SequelBlackboardStore.new(db).snapshot(mission_id: mission.id)
    expect(blackboard.dig("artifacts", "developer_impl", "value")).not_to be_nil
    expect(blackboard.dig("reviews", "reviewer_critique", "value")).not_to be_nil
  end
end
