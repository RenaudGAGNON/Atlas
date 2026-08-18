# frozen_string_literal: true

require "spec_helper"
require "atlas/swarm"
require "atlas/supervisor"

RSpec.describe Atlas::Supervisor::OfferSwarmStep do
  it "offers a step to a registered role via Swarm lite" do
    db = Sequel.sqlite(":memory:")
    Atlas::Mission::MissionDb.migrate!(db)
    Atlas::Swarm::SwarmDb.migrate!(db)

    result = described_class.new(db).call(mission_id: "m-sup", step_id: "design", role: "architect")
    expect(result).to be_success
    expect(result.value!.role).to eq("architect")
    expect(result.value!.open?).to be(true)
  end
end
