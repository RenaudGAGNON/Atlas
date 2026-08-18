# frozen_string_literal: true

require "spec_helper"
require "sequel"
require "fileutils"

RSpec.describe Atlas::Memory::Record do
  it "rejects invalid scope without raising for Result use cases" do
    expect do
      described_class.build(
        scope: :invalid,
        scope_id: "x",
        cognitive_type: :semantic,
        content: "hello"
      )
    end.to raise_error(Atlas::Types::ValidationError, /invalid scope/)
  end
end

RSpec.describe Atlas::Memory::RetainMemory do
  let(:db) { Atlas::Memory::MemoryDb.migrate!(Sequel.sqlite(":memory:")) }
  let(:store) { Atlas::Memory::SequelMemoryStore.new(db) }

  it "retains and recalls within project scope" do
    retain = described_class.new(store: store)
    result = retain.call(
      scope: :project,
      scope_id: "agentai",
      cognitive_type: :semantic,
      content: "OAuth uses PKCE flow"
    )
    expect(result).to be_success

    recall = Atlas::Memory::RecallMemory.new(store: store)
    hits = recall.call(query: "PKCE", scopes: ["project:agentai"], limit: 5)
    expect(hits).to be_success
    expect(hits.value!.first[:content]).to include("PKCE")
  end
end

RSpec.describe Atlas::Memory::QdrantMemoryAdapter do
  let(:db) { Atlas::Memory::MemoryDb.migrate!(Sequel.sqlite(":memory:")) }
  let(:fts) { Atlas::Memory::SequelMemoryStore.new(db) }

  it "falls back to FTS when Qdrant is down" do
    adapter = described_class.new(fts_store: fts, qdrant_url: "http://127.0.0.1:1", logger: ->(_msg) {})
    adapter.retain(
      content: "Atlas memory fabric keyword",
      scope: "project:test",
      cognitive_type: :semantic,
      metadata: {}
    )
    adapter.disable_qdrant!

    hits = adapter.recall(query: "fabric", scope: "project:test", limit: 5)
    expect(hits.first[:content]).to include("fabric")
  end
end

RSpec.describe Atlas::Memory::ProjectMemoryLayout do
  it "creates project layout directories" do
    root = Dir.mktmpdir("atlas-memory")
    result = described_class.new(root: root).call(project_slug: "agentai")
    expect(result).to be_success
    expect(Dir).to exist(File.join(root, "projects", "agentai"))
  ensure
    FileUtils.rm_rf(root)
  end
end

RSpec.describe Atlas::Memory::L0Projector do
  it "writes truncated USER.md projection" do
    root = Dir.mktmpdir("atlas-l0")
    projector = described_class.new(root: root, max_chars: 20)
    path = projector.sync_user!("this is a very long user memory content")
    expect(File.read(path).length).to be <= 20
  ensure
    FileUtils.rm_rf(root)
  end
end
