# frozen_string_literal: true

require "spec_helper"
require "sequel"
require "fileutils"
require "securerandom"
require_relative "support/mock_qdrant_http_server"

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

  it "upserts and searches via HTTP instead of an in-process hash" do
    server = Atlas::Memory::SpecSupport::MockQdrantHttpServer.new
    adapter = described_class.new(fts_store: fts, qdrant_url: server.url, logger: ->(_msg) {})
    retained = adapter.retain(
      content: "Qdrant hybrid vector memory",
      scope: "project:http",
      cognitive_type: :semantic,
      metadata: {}
    )

    expect(server.requests.map { |req| req[:method] }).to include("PUT")
    expect(server.collections.keys).to include(a_string_matching(/_d8\z/))

    hits = adapter.recall(query: "vector memory", scope: "project:http", limit: 5)
    expect(hits.first[:id]).to eq(retained[:id])
    expect(hits.first[:content]).to include("hybrid")
  ensure
    server&.shutdown
  end

  it "falls back to FTS when search fails mid-flight" do
    server = Atlas::Memory::SpecSupport::MockQdrantHttpServer.new(fail_search: true)
    adapter = described_class.new(fts_store: fts, qdrant_url: server.url, logger: ->(_msg) {})
    adapter.retain(
      content: "mid-flight degrade keyword",
      scope: "project:degrade",
      cognitive_type: :semantic,
      metadata: {}
    )

    hits = adapter.recall(query: "degrade", scope: "project:degrade", limit: 5)
    expect(hits.first[:content]).to include("degrade")
  ensure
    server&.shutdown
  end

  it "roundtrips against live Qdrant when opted in" do
    unless ENV["QDRANT_URL"].to_s.strip != "" && ENV["ATLAS_LIVE_QDRANT"] == "1"
      skip "set QDRANT_URL and ATLAS_LIVE_QDRANT=1"
    end

    adapter = described_class.new(fts_store: fts, qdrant_url: ENV["QDRANT_URL"], logger: ->(_msg) {})
    scope = "project:live_#{SecureRandom.hex(4)}"
    retained = adapter.retain(
      content: "live qdrant roundtrip #{SecureRandom.uuid}",
      scope: scope,
      cognitive_type: :semantic,
      metadata: {}
    )
    hits = adapter.recall(query: "roundtrip", scope: scope, limit: 5)
    expect(hits.map { |hit| hit[:id] }).to include(retained[:id])
  end
end

RSpec.describe Atlas::Memory::QdrantHttpClient do
  it "creates a collection, upserts a point, and searches" do
    server = Atlas::Memory::SpecSupport::MockQdrantHttpServer.new
    client = described_class.new(url: server.url)
    expect(client.ping).to be(true)

    client.ensure_collection("atlas_demo_d8", size: 8)
    client.upsert(collection: "atlas_demo_d8", id: "11111111-1111-4111-8111-111111111111", vector: [1.0] + ([0.0] * 7), payload: { fts_id: "a" })
    hits = client.search(collection: "atlas_demo_d8", vector: [1.0] + ([0.0] * 7), limit: 1)
    expect(hits.first["id"]).to eq("11111111-1111-4111-8111-111111111111")
  ensure
    server&.shutdown
  end
end

RSpec.describe Atlas::Memory::ReciprocalRankFusion do
  it "promotes ids that appear in both rankings" do
    fts = [{ id: "a" }, { id: "c" }]
    vector = [{ id: "b" }, { id: "a" }]
    merged = described_class.new.merge(fts, vector, limit: 3)
    expect(merged.map { |hit| hit[:id] }).to eq(%w[a b c])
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

RSpec.describe Atlas::Memory::EmbeddingFactory do
  it "uses hash embeddings without an API key" do
    expect(described_class.build(api_key: nil)).to be_a(Atlas::Memory::HashEmbedding)
    expect(described_class.build(api_key: nil).dimensions).to eq(8)
  end

  it "uses OpenAI embeddings when a key is present" do
    transport = lambda do |payload:, api_key:, base_url:|
      expect(api_key).to eq("sk-test")
      expect(payload[:input]).to include("hello")
      { "data" => [{ "embedding" => [0.1, 0.2, 0.3] }] }
    end

    embedder = described_class.build(api_key: "sk-test", transport: transport)
    expect(embedder).to be_a(Atlas::Memory::OpenaiEmbedding)
    expect(embedder.embed("hello")).to eq([0.1, 0.2, 0.3])
  end
end
