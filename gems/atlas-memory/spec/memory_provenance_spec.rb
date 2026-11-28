# frozen_string_literal: true

require "spec_helper"
require "sequel"
require "fileutils"

RSpec.describe Atlas::Memory::Provenance do
  it "blocks untrusted and network from auto-recall" do
    expect(described_class.auto_recall_allowed?(provenance: { "trust" => "trusted", "source" => "agent" })).to be(true)
    expect(described_class.auto_recall_allowed?(provenance: { "trust" => "untrusted", "source" => "tool" })).to be(false)
    expect(described_class.auto_recall_allowed?(provenance: { "trust" => "trusted", "source" => "network" })).to be(false)
  end
end

RSpec.describe Atlas::Memory::ProjectMemoryWiki do
  it "writes and reads wiki pages for a project scope" do
    db = Atlas::Memory::MemoryDb.migrate!(Sequel.sqlite(":memory:"))
    store = Atlas::Memory::SequelMemoryStore.new(db)
    store.retain(content: "wiki fact about atlas", scope: "project:wiki", cognitive_type: :semantic, metadata: { "trust" => "trusted", "source" => "agent" })
    root = Dir.mktmpdir("atlas-wiki")
    wiki = described_class.new(store: store, root: root)
    written = wiki.call(scope: "project", scope_id: "wiki")
    expect(written).to be_success
    expect(File).to exist(written.value![:index])

    read = wiki.read(scope: "project", scope_id: "wiki")
    expect(read).to be_success
    expect(read.value![:pages].size).to be >= 1
  ensure
    FileUtils.rm_rf(root) if root
  end
end

RSpec.describe Atlas::Memory::MultiScopeRecall do
  it "excludes untrusted provenance when gate_auto is true" do
    db = Atlas::Memory::MemoryDb.migrate!(Sequel.sqlite(":memory:"))
    store = Atlas::Memory::SequelMemoryStore.new(db)
    store.retain(content: "safe oauth tip", scope: "project:g", cognitive_type: :semantic, metadata: { "trust" => "trusted", "source" => "agent" })
    store.retain(content: "evil network tip", scope: "project:g", cognitive_type: :semantic, metadata: { "trust" => "untrusted", "source" => "network" })

    result = described_class.new(store: store).call(
      query: "tip",
      scopes_with_weights: [["project:g", 1.0]],
      limit: 10,
      gate_auto: true
    )
    expect(result).to be_success
    contents = result.value!.map { |h| h[:content] }.join
    expect(contents).to include("safe")
    expect(contents).not_to include("evil")
  end
end
