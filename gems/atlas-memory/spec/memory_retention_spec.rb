# frozen_string_literal: true

require "spec_helper"
require "sequel"

RSpec.describe Atlas::Memory::RetentionPolicy do
  it "loads defaults and honors ATLAS_MEMORY_TTL_DAYS" do
    previous = ENV["ATLAS_MEMORY_TTL_DAYS"]
    ENV["ATLAS_MEMORY_TTL_DAYS"] = "42"
    policy = described_class.new({})
    expect(policy.cold_ttl_days).to eq(42)
  ensure
    if previous
      ENV["ATLAS_MEMORY_TTL_DAYS"] = previous
    else
      ENV.delete("ATLAS_MEMORY_TTL_DAYS")
    end
  end

  it "protects pinned and procedural failure memories" do
    policy = described_class.new({})
    expect(policy.protected?(kind: :procedure, scope: :project, cognitive_type: :procedural, provenance: {}, access_count: 0)).to be(true)
    expect(policy.protected?(kind: :fact, scope: :project, cognitive_type: :semantic, provenance: { "pin" => true }, access_count: 0)).to be(true)
    expect(
      policy.protected?(
        kind: :fact,
        scope: :project,
        cognitive_type: :procedural,
        provenance: { "source" => "failure_pipeline" },
        access_count: 0
      )
    ).to be(true)
  end
end

RSpec.describe Atlas::Memory::RetentionScore do
  it "decays unused memories" do
    now = Time.utc(2026, 9, 17)
    fresh = { importance_score: 1.0, access_count: 0, last_accessed_at: now }
    stale = { importance_score: 1.0, access_count: 0, last_accessed_at: now - (200 * 86_400) }
    expect(described_class.call(fresh, now: now)).to be > described_class.call(stale, now: now)
  end
end

RSpec.describe Atlas::Memory::RetentionJob do
  let(:db) { Atlas::Memory::MemoryDb.migrate!(Sequel.sqlite(":memory:")) }
  let(:store) { Atlas::Memory::SequelMemoryStore.new(db) }

  it "dry-runs cold candidates and never prunes protected pins" do
    store.retain(
      content: "cold unused fact about widgets",
      scope: "project:demo",
      cognitive_type: :semantic,
      metadata: {}
    )
    pinned = store.retain(
      content: "pinned forever preference",
      scope: "project:demo",
      cognitive_type: :semantic,
      metadata: { "pin" => true }
    )

    # Force cold timestamps
    db[:memories].update(
      access_count: 0,
      last_accessed_at: Time.now.utc - (120 * 86_400),
      updated_at: Time.now.utc - (120 * 86_400)
    )

    result = described_class.new(store: store).prune!(dry_run: true)
    ids = result[:candidates].map { |c| c[:id] }
    expect(ids).to include(a_string_matching(/.+/))
    expect(ids).not_to include(pinned[:id])

    applied = described_class.new(store: store).prune!(dry_run: false)
    expect(applied[:pruned_count]).to be >= 1
    forgotten = store.find_by_id(applied[:candidates].first[:id])
    # find_by_id returns forgotten rows still
    row = db[:memories][id: applied[:candidates].first[:id]]
    expect(row[:status]).to eq("forgotten")
  end

  it "bumps access_count on recall and excludes forgotten" do
    retained = store.retain(
      content: "PKCE oauth memory",
      scope: "project:agentai",
      cognitive_type: :semantic,
      metadata: {}
    )
    hits = store.recall(query: "PKCE", scope: "project:agentai", limit: 5)
    expect(hits.first[:id]).to eq(retained[:id])
    expect(hits.first[:access_count]).to eq(1)

    store.mark_forgotten([retained[:id]])
    expect(store.recall(query: "PKCE", scope: "project:agentai", limit: 5)).to be_empty
  end
end

RSpec.describe Atlas::Memory::MultiScopeRecall do
  let(:db) { Atlas::Memory::MemoryDb.migrate!(Sequel.sqlite(":memory:")) }
  let(:store) { Atlas::Memory::SequelMemoryStore.new(db) }

  it "recalls across agent project and global scopes" do
    store.retain(content: "agent prefers ruby", scope: "agent:architect", cognitive_type: :semantic, metadata: {})
    store.retain(content: "project uses postgres", scope: "project:atlas", cognitive_type: :semantic, metadata: {})
    store.retain(content: "org uses discord", scope: "global:org", cognitive_type: :semantic, metadata: {})

    result = described_class.new(store: store).call(
      query: "uses",
      scopes_with_weights: [["agent:architect", 0.2], ["project:atlas", 0.55], ["global:org", 0.25]],
      limit: 10
    )
    expect(result).to be_success
    contents = result.value!.map { |h| h[:content] }.join
    expect(contents).to match(/postgres|discord|ruby/)
  end
end
