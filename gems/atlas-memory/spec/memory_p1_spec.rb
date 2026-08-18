# frozen_string_literal: true

require "spec_helper"
require "webmock/rspec" if defined?(WebMock)

RSpec.describe Atlas::Memory::HindsightAdapter do
  let(:db) { Atlas::Memory::MemoryDb.migrate!(Sequel.sqlite(":memory:")) }
  let(:fallback) { Atlas::Memory::SequelMemoryStore.new(db) }

  it "delegates retain/recall to fallback when URL is empty" do
    adapter = described_class.new(url: "", fallback: fallback)
    adapter.retain(context: { content: "fact", scope: "project:test", cognitive_type: :semantic })
    hits = adapter.recall(query: { text: "fact", scope: "project:test", limit: 5 })
    expect(hits.first[:content]).to include("fact")
  end

  it "calls HTTP endpoints when configured" do
    http = Class.new do
      def request(_uri, _request)
        response = Object.new
        def response.is_a?(klass)
          klass == Net::HTTPSuccess
        end
        def response.body
          { hits: [{ content: "from hindsight" }] }.to_json
        end
        response
      end
    end.new

    adapter = described_class.new(url: "http://hindsight.local", fallback: fallback, http: http)
    hits = adapter.recall(query: { text: "oauth" })
    expect(hits.first[:content]).to eq("from hindsight")
  end
end

RSpec.describe Atlas::Memory::FailureMemoryPipeline do
  let(:db) { Atlas::Memory::FailuresDb.migrate!(Sequel.sqlite(":memory:")) }
  let(:store) { Atlas::Memory::SequelMemoryStore.new(db) }
  let(:pipeline) { described_class.new(db: db, memory_store: store) }

  it "promotes failure to procedural rule and recalls before retry" do
    captured = pipeline.capture_failure(
      project_id: "agentai",
      task_id: "deploy",
      attempt_id: "a1",
      root_cause: "healthcheck failed"
    )
    expect(captured).to be_success

    pipeline.promote_to_procedural(
      failure_id: captured.value![:id],
      preventive_rule: "Never mark compose successful until dependents pass healthcheck."
    )

    recall = pipeline.recall_rules_before_retry(project_id: "agentai")
    expect(recall.value![:injection]).to include("healthcheck")
  end
end

RSpec.describe Atlas::Memory::DecisionsRepository do
  let(:db) { Atlas::Memory::FailuresDb.migrate!(Sequel.sqlite(":memory:")) }
  let(:repo) { described_class.new(db) }

  it "stores and searches decisions by query" do
    repo.create(
      project_id: "agentai",
      summary: "Use postgres for persistence",
      chosen: { engine: "postgres" },
      rejected: [{ option: "sqlite", reason: "concurrency" }],
      rationale: "postgres handles concurrent writes"
    )

    hits = repo.search(project_id: "agentai", query: "postgres")
    expect(hits.first[:rationale]).to include("concurrent")
  end
end

RSpec.describe Atlas::Memory::ReflectJob do
  it "schedules reflect without blocking caller" do
    provider = Class.new do
      def reflect(job:)
        @last = job
      end

      attr_reader :last
    end.new

    job = described_class.new(provider: provider)
    scheduled = job.schedule_reflect(project_id: "agentai")
    expect(scheduled[:project_id]).to eq("agentai")
  end
end

RSpec.describe Atlas::Context::BuildContext do
  let(:db) { Atlas::Memory::FailuresDb.migrate!(Sequel.sqlite(":memory:")) }
  let(:decisions_repo) { Atlas::Memory::DecisionsRepository.new(db) }

  it "injects decision recall into decisions slot" do
    decisions_repo.create(
      project_id: "agentai",
      summary: "PKCE for OAuth",
      chosen: { flow: "pkce" },
      rejected: []
    )

    builder = described_class.new(
      decisions_recall: ->(query:, limit:) { decisions_repo.search(project_id: "agentai", query: query, limit: limit) }
    )

    plan = builder.call(window: 32_000).value!
    decisions_slot = plan.slots.find { |s| s.name == :decisions }
    expect(decisions_slot.content).to include("PKCE")
  end
end
