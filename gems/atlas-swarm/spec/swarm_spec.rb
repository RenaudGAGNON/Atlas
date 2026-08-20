# frozen_string_literal: true

require "spec_helper"
require "atlas/swarm"
require "fileutils"
require "tmpdir"

RSpec.describe Atlas::Swarm do
  let(:tmpdir) { Dir.mktmpdir("atlas-swarm") }
  let(:db) do
    database = Sequel.sqlite(File.join(tmpdir, "swarm.db"))
    Atlas::Mission::MissionDb.migrate!(database)
    described_class::SwarmDb.migrate!(database)
  end
  let(:bus) { described_class::MessageBus.new(redis_url: nil) }
  let(:registry) { described_class::AgentRegistry.new(db) }
  let(:offer_step) { described_class::OfferStep.new(db, bus: bus) }
  let(:claim_step) { described_class::ClaimStep.new(db, bus: bus) }
  let(:complete_step) { described_class::CompleteStep.new(db, bus: bus) }

  after { FileUtils.remove_entry(tmpdir) if tmpdir && File.directory?(tmpdir) }

  it "registers a local agent with heartbeat metadata" do
    result = described_class::RegisterAgent.new(db).call(role: "developer", team: "dev")
    expect(result).to be_success
    agent = result.value!
    expect(agent.role).to eq("developer")
    expect(agent.team).to eq("dev")
    expect(agent.host).not_to be_empty
    expect(agent.last_heartbeat).not_to be_nil
  end

  it "lets two logical agents claim sequential DAG steps without deadlock" do
    architect = registry.register(role: "architect", team: "dev", id: "agent-architect")
    developer = registry.register(role: "developer", team: "dev", id: "agent-developer")
    mission_id = "mission-dag-1"

    expect(offer_step.call(mission_id: mission_id, step_id: "design", role: "architect")).to be_success
    expect(
      offer_step.call(mission_id: mission_id, step_id: "implement", role: "developer", depends_on: ["design"])
    ).to be_success

    pending = claim_step.call(agent_id: developer.id, mission_id: mission_id, step_id: "implement")
    expect(pending).to be_failure
    expect(pending.failure.code).to eq(:dependency_pending)

    outcomes = Queue.new
    developer_thread = Thread.new do
      claimed = nil
      80.times do
        result = claim_step.call(agent_id: developer.id, mission_id: mission_id, step_id: "implement")
        if result.success?
          claimed = result
          break
        end
        sleep 0.02
      end
      complete_step.call(agent_id: developer.id, mission_id: mission_id, step_id: "implement") if claimed&.success?
      outcomes.push([:developer, claimed])
    end
    architect_thread = Thread.new do
      result = claim_step.call(agent_id: architect.id, mission_id: mission_id, step_id: "design")
      complete_step.call(agent_id: architect.id, mission_id: mission_id, step_id: "design") if result.success?
      outcomes.push([:architect, result])
    end

    [architect_thread, developer_thread].each { |thread| thread.join(5) }
    collected = {}
    2.times do
      role, result = outcomes.pop
      collected[role] = result
    end

    expect(collected[:architect]).to be_success
    expect(collected[:developer]).to be_success
    expect(collected[:architect].value!.step_id).to eq("design")
    expect(collected[:developer].value!.step_id).to eq("implement")

    status = described_class::SwarmStatus.new(db, bus: bus).call(mission_id: mission_id)
    expect(status[:mode]).to eq("lite")
    expect(status[:discovery]).to eq(false)
    expect(status[:multi_host]).to eq(false)
    expect(status[:offers].map { |offer| offer[:status] }).to contain_exactly("completed", "completed")
    expect(bus.backend.messages.map { |msg| msg[:channel] }).to include("atlas:swarm:mission-dag-1")
    expect(described_class::EventLog.new(db).list(mission_id: mission_id).map { |row| row[:kind] })
      .to include("swarm.offered", "swarm.claimed", "swarm.completed")
  end

  it "rejects a claim from a mismatched role" do
    registry.register(role: "reviewer", team: "dev", id: "agent-reviewer")
    offer_step.call(mission_id: "m-role", step_id: "design", role: "architect")
    result = claim_step.call(agent_id: "agent-reviewer", mission_id: "m-role", step_id: "design")
    expect(result).to be_failure
    expect(result.failure.code).to eq(:role_mismatch)
  end

  it "rejects a claim from an agent whose heartbeat has expired" do
    agent = registry.register(role: "developer", team: "dev", id: "agent-stale")
    db[:swarm_agents].where(id: agent.id).update(last_heartbeat: Time.now - (24 * 3600))
    offer_step.call(mission_id: "m-ttl", step_id: "implement", role: "developer")

    result = claim_step.call(agent_id: agent.id, mission_id: "m-ttl", step_id: "implement")
    expect(result).to be_failure
    expect(result.failure.code).to eq(:heartbeat_expired)
  end

  it "marks expired agents as stale in swarm status" do
    live = registry.register(role: "architect", team: "dev", id: "agent-live")
    stale = registry.register(role: "developer", team: "dev", id: "agent-expired")
    db[:swarm_agents].where(id: stale.id).update(last_heartbeat: Time.now - (24 * 3600))

    status = described_class::SwarmStatus.new(db, bus: bus).call
    agents = status[:agents].to_h { |row| [row[:id], row] }
    expect(status[:multi_host]).to eq(false)
    expect(status[:discovery]).to eq(false)
    expect(status[:heartbeat_ttl]).to eq(Atlas::Swarm::AgentInstance.heartbeat_ttl)
    expect(agents[live.id][:stale]).to be(false)
    expect(agents[live.id][:freshness]).to eq("live")
    expect(agents[stale.id][:stale]).to be(true)
    expect(agents[stale.id][:freshness]).to eq("stale")
  end
end
