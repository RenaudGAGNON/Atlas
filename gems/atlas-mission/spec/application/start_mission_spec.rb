# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Mission::StartMission do
  include_context "mission database"

  let(:oauth_path) { File.expand_path("../../../../examples/missions/oauth.yml", __dir__) }

  it "persists a BMAD stub mission from YAML" do
    result = described_class.new(db).call(path: oauth_path)

    expect(result).to be_success
    mission = result.value!
    expect(mission.objective).to include("OAuth")
    expect(mission.step_runs.map(&:step_id)).to eq(
      %w[architect_design developer_impl reviewer_critique]
    )
    expect(mission.step_runs.all?(&:pending?)).to be true
  end
end
