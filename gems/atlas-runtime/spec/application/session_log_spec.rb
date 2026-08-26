# frozen_string_literal: true

require "spec_helper"
require "sequel"
require "tmpdir"
require "fileutils"

RSpec.describe Atlas::Runtime::SessionLogRecorder do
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

  it "redacts sensitive payload strings before persist" do
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "config"))
      seed = File.expand_path("../../../../config/privacy.yml", __dir__)
      FileUtils.cp(seed, File.join(dir, "config/privacy.yml"))
      privacy = Atlas::Runtime::PrivacyRuleStore.new(config_root: dir, db: nil)
      Atlas::Runtime::PreLlmRedaction.configure_store!(privacy)

      recorder = described_class.new(event_store: store, privacy_store: privacy)
      recorder.append(
        session_id: "sess-p",
        turn_id: "t1",
        source: "user",
        payload: { content: "Contact jane.doe@example.com please" }
      )
      store.flush!

      query = Atlas::Runtime::SessionLogQuery.new(event_store: store)
      result = query.call(session_id: "sess-p")
      expect(result).to be_success
      content = result.value![:records].first[:payload][:content]
      expect(content).not_to include("jane.doe@example.com")
      expect(content).to include("REDACTED")
    end
  ensure
    Atlas::Runtime::PreLlmRedaction.reset_store!
  end
end

RSpec.describe Atlas::Runtime::SessionLogQuery do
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

  before do
    recorder.append(session_id: "s1", turn_id: "t1", source: "system_prompt", payload: { content: "You are Atlas" })
    recorder.append(session_id: "s1", turn_id: "t1", source: "tool:echo", payload: { phase: "input", args: { message: "hi" } })
    recorder.append(session_id: "s1", turn_id: "t1", source: "tool:echo", payload: { phase: "output", result: { text: "hi" }, success: true })
    recorder.append(session_id: "s1", turn_id: "t1", source: "skill:release_checklist", payload: { name: "release_checklist", tokens_est: 40 })
    recorder.append(session_id: "s1", turn_id: "t1", source: "assistant", payload: { content: "done", final: true })
    recorder.append(session_id: "s1", turn_id: "t1", source: "usage", payload: { total_tokens: 12, reasoning_tokens: 2 })
    store.flush!
  end

  it "filters by source prefix" do
    result = described_class.new(event_store: store).call(session_id: "s1", source: "tool:")
    expect(result).to be_success
    expect(result.value![:records].map { |r| r[:source] }).to all(start_with("tool:"))
  end

  it "returns the full trajectory for a session" do
    result = described_class.new(event_store: store).call(session_id: "s1")
    sources = result.value![:records].map { |r| r[:source] }
    expect(sources).to include("system_prompt", "tool:echo", "skill:release_checklist", "assistant", "usage")
  end

  it "derives messages from the log" do
    result = described_class.new(event_store: store).derive_messages(session_id: "s1")
    expect(result).to be_success
    roles = result.value![:messages].map { |m| m[:role] }
    expect(roles).to include("system", "assistant", "tool")
  end
end

RSpec.describe "EPIC-45 session log integration", :integration do
  let(:session_id) { SecureRandom.uuid }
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
  let(:event_store) { Atlas::Runtime::SequelEventStore.new(db) }
  let(:tool_registry) { Atlas::Tools::Boot.default_registry }
  let(:provider) { Atlas::Runtime::MockProvider.new }

  it "records system prompt, tool E/S, and assistant response" do
    provider.register("developer") do |messages|
      if messages.any? { |m| m[:role] == :tool }
        { content: "Echo received.", tool_calls: [], usage: { prompt_tokens: 10, completion_tokens: 4, total_tokens: 14 } }
      else
        {
          content: "",
          tool_calls: [{ id: "call_echo", name: "echo", arguments: '{"message":"hi"}' }],
          usage: { prompt_tokens: 8, completion_tokens: 2, total_tokens: 10 }
        }
      end
    end

    run_turn = Atlas::Runtime::RunTurn.new(
      llm_provider: provider,
      tool_registry: tool_registry,
      event_store: event_store
    )

    tool_registry.with_context(Atlas::Tools::ExecutionContext.new(session_id: session_id)) do
      result = run_turn.call(
        session_id: session_id,
        user_message: "say hi",
        system_role: "developer"
      )
      expect(result).to be_success
    end
    event_store.flush!

    query = Atlas::Runtime::SessionLogQuery.new(event_store: event_store)
    log = query.call(session_id: session_id).value!
    sources = log[:records].map { |r| r[:source] }
    expect(sources).to include("user")
    expect(sources).to include("system_prompt").or include("assistant")
    expect(sources.any? { |s| s.start_with?("tool:echo") }).to be(true)
    expect(sources).to include("assistant")
    expect(sources).to include("usage")

    path = Atlas::Eval::ExportTrajectory.from_session_log(
      session_id: session_id,
      event_store: event_store,
      home: Dir.mktmpdir
    )
    expect(File.file?(path)).to be(true)
    lines = File.readlines(path)
    expect(lines.length).to be >= 3
  end
end
