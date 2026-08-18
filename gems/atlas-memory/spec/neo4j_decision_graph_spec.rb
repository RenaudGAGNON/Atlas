# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Memory::DecisionGraphCypher do
  it "builds MERGE statements for decision, chosen and rejected options" do
    statements = described_class.sync_decision(
      id: "d-1",
      project_id: "agentai",
      summary: "Use postgres for persistence",
      chosen: { engine: "postgres" },
      rejected: [{ option: "sqlite", reason: "concurrency" }],
      rationale: "postgres handles concurrent writes",
      author: "architect",
      created_at: Time.utc(2026, 8, 18, 12, 0, 0)
    )

    expect(statements.size).to eq(3)
    expect(statements.first[:cypher]).to include("MERGE (d:Decision {id: $decision_id})")
    expect(statements.first[:params]).to include(
      decision_id: "d-1",
      project_id: "agentai",
      summary: "Use postgres for persistence"
    )
    expect(statements[1][:cypher]).to include("MERGE (d)-[:CHOSE]->(o)")
    expect(statements[2][:cypher]).to include("MERGE (d)-[r:REJECTED]->(o)")
    expect(statements[2][:params]).to include(option_key: "sqlite", reason: "concurrency")
  end

  it "builds rationale query with project filter" do
    query = described_class.query_rationale(project_id: "agentai", query: "why postgres", limit: 5)

    expect(query[:cypher]).to include("Project {id: $project_id}")
    expect(query[:params]).to include(project_id: "agentai", term: "why", limit: 5)
  end
end

RSpec.describe Atlas::Memory::Neo4jDecisionGraphAdapter do
  let(:driver) do
    Class.new do
      attr_reader :statements, :queries

      def initialize
        @statements = []
        @queries = []
      end

      def ping
        true
      end

      def run(cypher, params = {})
        if cypher.include?("RETURN d.id")
          @queries << { cypher: cypher, params: params }
          [{ "row" => ["d-1", "Use postgres", "concurrent writes", [{ "option" => "sqlite", "reason" => "concurrency" }]] }]
        else
          @statements << { cypher: cypher, params: params }
          []
        end
      end
    end.new
  end

  let(:adapter) { described_class.new(driver: driver) }

  it "syncs a decision through the driver" do
    ok = adapter.sync_decision(
      decision: {
        id: "d-1",
        project_id: "agentai",
        summary: "Use postgres",
        chosen: { engine: "postgres" },
        rejected: [{ option: "sqlite", reason: "concurrency" }],
        rationale: "concurrent writes"
      }
    )

    expect(ok).to be(true)
    expect(driver.statements.size).to eq(3)
  end

  it "queries rationale and maps rows" do
    hits = adapter.query_rationale(project_id: "agentai", query: "postgres", limit: 3)

    expect(hits.first).to include(
      id: "d-1",
      summary: "Use postgres",
      rationale: "concurrent writes",
      source: :neo4j
    )
    expect(hits.first[:rejected].first).to include(option: "sqlite", reason: "concurrency")
  end
end

RSpec.describe Atlas::Memory::SyncDecisionsToGraph do
  let(:db) { Atlas::Memory::FailuresDb.migrate!(Sequel.sqlite(":memory:")) }
  let(:repo) { Atlas::Memory::DecisionsRepository.new(db) }
  let(:driver) do
    Class.new do
      attr_reader :synced

      def initialize
        @synced = []
      end

      def ping
        true
      end

      def run(_cypher, _params = {})
        []
      end
    end.new
  end
  let(:graph) { Atlas::Memory::Neo4jDecisionGraphAdapter.new(driver: driver) }

  it "syncs all project decisions when graph is available" do
    repo.create(
      project_id: "agentai",
      summary: "Use postgres",
      chosen: { engine: "postgres" },
      rejected: [],
      rationale: "concurrency"
    )

    result = described_class.new(decisions_repo: repo, graph_store: graph).call(project_id: "agentai")
    expect(result).to be_success
    expect(result.value!.synced).to eq(1)
    expect(result.value!.graph_available).to be(true)
  end

  it "reports graph unavailable without syncing" do
    null_graph = Atlas::Memory::NullDecisionGraphAdapter.new
    result = described_class.new(decisions_repo: repo, graph_store: null_graph).call(project_id: "agentai")

    expect(result.value!.graph_available).to be(false)
    expect(result.value!.synced).to eq(0)
  end
end

RSpec.describe Atlas::Memory::QueryDecisionsGraph do
  let(:db) { Atlas::Memory::FailuresDb.migrate!(Sequel.sqlite(":memory:")) }
  let(:repo) { Atlas::Memory::DecisionsRepository.new(db) }

  before do
    repo.create(
      project_id: "agentai",
      summary: "Use postgres for persistence",
      chosen: { engine: "postgres" },
      rejected: [{ option: "sqlite", reason: "concurrency" }],
      rationale: "postgres handles concurrent writes"
    )
  end

  it "falls back to PG FTS when Neo4j is unavailable" do
    result = described_class.new(
      graph_store: Atlas::Memory::NullDecisionGraphAdapter.new,
      decisions_repo: repo
    ).call(project_id: "agentai", query: "postgres")

    expect(result).to be_success
    expect(result.value![:source]).to eq(:postgres)
    expect(result.value![:hits].first[:rationale]).to include("concurrent")
  end

  it "uses Neo4j when available" do
    graph = instance_double(Atlas::Memory::Neo4jDecisionGraphAdapter, available?: true)
    allow(graph).to receive(:query_rationale).and_return(
      [{ id: "d-1", summary: "Use postgres", rationale: "from graph", rejected: [], source: :neo4j }]
    )

    result = described_class.new(graph_store: graph, decisions_repo: repo).call(
      project_id: "agentai",
      query: "postgres"
    )

    expect(result.value![:source]).to eq(:neo4j)
    expect(result.value![:hits].first[:rationale]).to eq("from graph")
  end
end
