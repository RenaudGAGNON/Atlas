# frozen_string_literal: true

require "spec_helper"
require "atlas/admin"
require "rack/mock"

RSpec.describe Atlas::Admin::App do
  let(:db) { Atlas::Mission::MissionDb.migrate!(Sequel.sqlite(":memory:")) }
  let(:graph_store) { Atlas::Memory::NullDecisionGraphAdapter.new }
  let(:app) { described_class.new(db: db, graph_store: graph_store) }
  let(:request) { Rack::MockRequest.new(app) }

  before do
    Atlas::Memory::FailuresDb.migrate!(db)
    mission = Atlas::Mission::Mission.new(
      id: "mission-admin-1",
      team_id: "dev",
      objective: "Ship oauth",
      status: "running"
    )
    Atlas::Mission::MissionRepository.new(db).save!(mission)
    Atlas::Mission::SequelBlackboardStore.new(db).write(
      mission_id: "mission-admin-1",
      section: "design",
      key: "choice",
      value: "pkce"
    )
    Atlas::Memory::DecisionsRepository.new(db).create(
      project_id: "agentai",
      summary: "Use postgres for persistence",
      chosen: { engine: "postgres" },
      rejected: [{ option: "sqlite", reason: "concurrency" }]
    )
  end

  it "returns health JSON" do
    response = request.get("/health")
    expect(response.status).to eq(200)
    payload = JSON.parse(response.body)
    expect(payload["status"]).to eq("ok")
  end

  it "lists missions from the database" do
    response = request.get("/missions")
    expect(response.status).to eq(200)
    missions = JSON.parse(response.body).fetch("missions")
    expect(missions.first["id"]).to eq("mission-admin-1")
    expect(missions.first["objective"]).to include("oauth")
  end

  it "returns mission status and blackboard JSON" do
    response = request.get("/missions/mission-admin-1")
    expect(response.status).to eq(200)
    payload = JSON.parse(response.body)
    expect(payload.dig("mission", "status")).to eq("running")
    expect(payload.dig("blackboard", "design", "choice", "value")).to eq("pkce")
  end

  it "renders a mission web_view HTML page" do
    response = request.get("/missions/mission-admin-1/view")
    expect(response.status).to eq(200)
    expect(response.content_type).to include("text/html")
    expect(response.body).to include("mission-admin-1")
    expect(response.body).to include("pkce")
    expect(response.body).to include("<table")
  end

  it "returns graph JSON and HTML view with node labels" do
    json_response = request.get("/graph/agentai")
    expect(json_response.status).to eq(200)
    nodes = JSON.parse(json_response.body).fetch("nodes")
    labels = nodes.map { |node| node["label"] }
    expect(labels).to include("Use postgres for persistence")

    html_response = request.get("/graph/agentai/view")
    expect(html_response.status).to eq(200)
    expect(html_response.content_type).to include("text/html")
    expect(html_response.body).to include("Use postgres for persistence")
  end
end
