# frozen_string_literal: true

require "spec_helper"
require "tmpdir"

RSpec.describe Atlas::Memory::ExportDecisionGraph do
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

  it "builds node labels from PG decisions when Neo4j is unavailable" do
    result = described_class.new(
      graph_store: Atlas::Memory::NullDecisionGraphAdapter.new,
      decisions_repo: repo
    ).call(project_id: "agentai")

    expect(result).to be_success
    snapshot = result.value!
    expect(snapshot[:source]).to eq(:postgres)
    labels = snapshot[:nodes].map { |node| node[:label] }
    expect(labels).to include("Use postgres for persistence", "postgres", "sqlite", "agentai")
  end
end

RSpec.describe Atlas::Memory::RenderDecisionGraphHtml do
  it "embeds decision labels in a self-contained HTML document" do
    html = described_class.new.call(
      project_id: "agentai",
      nodes: [
        { id: "project:agentai", label: "agentai", type: "project" },
        { id: "decision:d-1", label: "Use postgres for persistence", type: "decision" },
        { id: "option:sqlite", label: "sqlite", type: "option" }
      ],
      edges: [
        { from: "decision:d-1", to: "project:agentai", type: "IN_PROJECT" }
      ],
      source: :postgres
    )

    expect(html).to include("<svg")
    expect(html).to include("Use postgres for persistence")
    expect(html).to include("sqlite")
    expect(html).to include("agentai")
  end
end

RSpec.describe Atlas::Memory::DecisionGraphCypher do
  it "builds an export query filtered by project" do
    query = described_class.export_graph(project_id: "agentai")
    expect(query[:cypher]).to include("Project {id: $project_id}")
    expect(query[:params]).to include(project_id: "agentai")
  end
end
