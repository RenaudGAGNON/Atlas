# frozen_string_literal: true

require "spec_helper"
require "atlas/admin"
require "atlas/gateway"
require "rack/mock"
require "atlas/runtime"
require "atlas/supervisor"

RSpec.describe Atlas::Admin::App do
  let(:db) { Atlas::Mission::MissionDb.migrate!(Sequel.sqlite(":memory:")) }
  let(:graph_store) { Atlas::Memory::NullDecisionGraphAdapter.new }
  let(:app) { described_class.new(db: db, graph_store: graph_store) }
  let(:request) { Rack::MockRequest.new(app) }

  before do
    Atlas::Memory::FailuresDb.migrate!(db)
    db.create_table?(:runtime_events) do
      primary_key :id
      String :session_id, null: false
      String :turn_id, null: false
      String :kind, null: false
      String :payload, text: true, null: false, default: "{}"
      DateTime :occurred_at, null: false
    end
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
    db[:runtime_events].insert(
      session_id: "sess-1",
      turn_id: "t1",
      kind: "SpanRecorded",
      payload: { kind: "turn", duration_ms: 12 }.to_json,
      occurred_at: Time.now.utc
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
    expect(response.body).to include("/assets/pico.min.css")
    expect(response.body).to include("data-theme=\"dark\"")
    expect(response.body).to include("standalone")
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

  it "exposes v1 sessions and trace" do
    response = request.get("/v1/sessions")
    expect(response.status).to eq(200)
    sessions = JSON.parse(response.body).fetch("sessions")
    expect(sessions.map { |s| s["id"] }).to include("sess-1")

    trace = request.get("/v1/sessions/sess-1/trace")
    expect(trace.status).to eq(200)
    expect(JSON.parse(trace.body).fetch("count")).to be >= 1
  end

  it "exposes v1 plugins and menu" do
    boot = Atlas::Boot.for(surface: :admin, load_mcp: false, load_plugins: true)
    app_with_boot = described_class.new(db: db, graph_store: graph_store, boot: boot)
    req = Rack::MockRequest.new(app_with_boot)

    plugins = JSON.parse(req.get("/v1/plugins").body)
    expect(plugins["plugins"].map { |p| p["name"] }).to include("codegraph")

    menu = JSON.parse(req.get("/v1/menu").body)
    expect(menu["menu"].map { |m| m["id"] }).to include("dashboard")
  end

  it "exposes privacy rules API with preview" do
    app_privacy = described_class.new(db: db, graph_store: graph_store, config_root: Dir.pwd)
    req = Rack::MockRequest.new(app_privacy)

    get = req.get("/v1/privacy")
    expect(get.status).to eq(200)
    body = JSON.parse(get.body)
    expect(body["rules"].map { |r| r["id"] }).to include("email")
    expect(body["store"]).to be_a(String)
    expect(body["profile"]).to include("first_name", "last_name", "aliases")

    put = req.put(
      "/v1/privacy",
      "CONTENT_TYPE" => "application/json",
      input: JSON.generate(
        body.merge(
          "store" => "db",
          "profile" => { "first_name" => "Renaud", "last_name" => "Test", "aliases" => [] }
        )
      )
    )
    expect(put.status).to eq(200)

    preview = req.post(
      "/v1/privacy/preview",
      "CONTENT_TYPE" => "application/json",
      input: JSON.generate({ text: "hello Renaud Test and jane.doe@example.com" })
    )
    expect(preview.status).to eq(200)
    redacted = JSON.parse(preview.body)["redacted"]
    expect(redacted).to include("[REDACTED:email]")
    expect(redacted).to include("[REDACTED:profile_full_name]")
    expect(redacted).not_to include("Renaud Test")

    menu = JSON.parse(req.get("/v1/menu").body)
    expect(menu["menu"].map { |m| m["id"] }).to include("privacy")
  end

  it "requires bearer token when ATLAS_OPERATOR_TOKEN is set" do
    ENV["ATLAS_OPERATOR_TOKEN"] = "secret"
    secured = described_class.new(db: db, graph_store: graph_store)
    req = Rack::MockRequest.new(secured)
    expect(req.get("/v1/missions").status).to eq(401)
    ok = req.get("/v1/missions", "HTTP_AUTHORIZATION" => "Bearer secret")
    expect(ok.status).to eq(200)
  ensure
    ENV.delete("ATLAS_OPERATOR_TOKEN")
  end

  it "lists teams, roles, and cron" do
    boot = Atlas::Boot.for(surface: :admin, load_mcp: false, load_plugins: false)
    app_with_boot = described_class.new(db: db, graph_store: graph_store, boot: boot, config_root: Dir.pwd)
    req = Rack::MockRequest.new(app_with_boot)

    teams = JSON.parse(req.get("/v1/teams").body)
    expect(teams["teams"].map { |t| t["id"] }).to include("dev")

    roles = JSON.parse(req.get("/v1/roles").body)
    expect(roles["roles"].map { |r| r["id"] }).to include("architect")

    cron = JSON.parse(req.get("/v1/cron").body)
    expect(cron).to have_key("runs")
    expect(cron).to have_key("workflow_paths")
    expect(cron).to have_key("scheduled_jobs")
  end

  it "exposes effective Discord gateway config" do
    boot = Atlas::Boot.for(surface: :admin, load_mcp: false, load_plugins: false)
    app_with_boot = described_class.new(db: db, graph_store: graph_store, boot: boot, config_root: Dir.pwd)
    req = Rack::MockRequest.new(app_with_boot)

    gateway = JSON.parse(req.get("/v1/gateway").body)
    expect(gateway["surface"]).to eq("discord")
    expect(gateway["config_present"]).to eq(true)
    expect(gateway["token_env"]).to eq("DISCORD_BOT_TOKEN")
    expect(gateway["allowed_users"]).to include("427931391989121024")
    expect(gateway["pairing_enabled"]).to eq(true)
    expect(gateway["pairing_code"]).to eq("ATLAS-PAIR")
    expect(gateway["agent_bindings"]).to include(
      hash_including(
        "agent_id" => "architect",
        "channel_id" => "1544152573441876039"
      )
    )
    expect(gateway).to have_key("service_channels")
  end

  it "deletes a chat thread via DELETE /v1/chat/threads/:id" do
    store = Atlas::Gateway::SequelConversationStore.new(db)
    bridge = Struct.new(:conversation_store).new(store)
    chat_app = described_class.new(db: db, graph_store: graph_store, chat_bridge: bridge)
    req = Rack::MockRequest.new(chat_app)

    thread = store.find_or_create_thread!(
      surface: "web",
      user_id: "web-operator",
      channel_id: "web-default",
      title: "To delete"
    )
    store.append_message!(thread_id: thread[:id], role: "user", content: "bye")

    deleted = req.delete("/v1/chat/threads/#{thread[:id]}")
    expect(deleted.status).to eq(200)
    expect(JSON.parse(deleted.body)["deleted"]).to eq(thread[:id])
    expect(store.get_thread(thread[:id])).to be_nil

    missing = req.delete("/v1/chat/threads/#{SecureRandom.uuid}")
    expect(missing.status).to eq(404)
  end

  it "updates chat thread category via PUT /v1/chat/threads/:id" do
    store = Atlas::Gateway::SequelConversationStore.new(db)
    bridge = Struct.new(:conversation_store).new(store)
    chat_app = described_class.new(db: db, graph_store: graph_store, chat_bridge: bridge)
    req = Rack::MockRequest.new(chat_app)

    thread = store.find_or_create_thread!(
      surface: "web",
      user_id: "web-operator",
      channel_id: "web-cat",
      title: "Categorize me"
    )
    updated = req.put(
      "/v1/chat/threads/#{thread[:id]}",
      "CONTENT_TYPE" => "application/json",
      input: JSON.generate({ category: "Atlas" })
    )
    expect(updated.status).to eq(200)
    body = JSON.parse(updated.body)
    expect(body.dig("thread", "category")).to eq("Atlas")

    listed = JSON.parse(req.get("/v1/chat/threads?surface=web").body)
    expect(listed["categories"]).to include("Atlas")
    expect(listed["by_category"].keys).to include("Atlas")
  end

  it "serves the SPA shell" do
    response = request.get("/")
    expect(response.status).to eq(200)
    expect(response.content_type).to include("text/html")
  end
end

RSpec.describe Atlas::Admin::BearerAuth do
  it "allows all when token unset" do
    auth = described_class.new(token: nil)
    req = Rack::Request.new(Rack::MockRequest.env_for("/"))
    expect(auth.enabled?).to eq(false)
    expect(auth.authorized?(req)).to eq(true)
  end
end

RSpec.describe Atlas::Gateway::WebChannelAdapter do
  it "enqueues user messages and records outbound" do
    adapter = described_class.new
    adapter.start
    id = adapter.enqueue_user_message(user_id: "u1", channel_id: "c1", content: "hi")
    expect(id).not_to be_nil
    expect(adapter.messages_for("c1").last[:content]).to eq("hi")
    event = adapter.read_event(timeout: 0.1)
    expect(event.content).to eq("hi")
  end
end
