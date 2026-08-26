# frozen_string_literal: true

require "spec_helper"
require "sequel"
require "tmpdir"
require "fileutils"
require "yaml"

RSpec.describe Atlas::Supervisor::ToolStagingStore do
  it "stages a tool and promotes to tools/" do
    Dir.mktmpdir do |root|
      store = described_class.new(config_root: root)
      item = store.stage_tool!(source_path: "tools/locate.rb", content: "# frozen_string_literal: true\nputs 1\n")
      expect(item.status).to eq("pending")
      expect(File.file?(File.join(root, item.staging_path))).to be(true)

      store.update!(item.id, status: "validated", validation: { "accepted" => true })
      result = store.promote!(store.find(item.id))
      expect(File.file?(result[:target])).to be(true)
      reg = store.promoted_registry
      expect(reg["tools"].map { |t| t["name"] }).to include("locate")
    end
  end
end

RSpec.describe Atlas::Supervisor::PromotionValidator do
  it "accepts clean ruby tool" do
    Dir.mktmpdir do |root|
      staging = Atlas::Supervisor::ToolStagingStore.new(config_root: root)
      item = staging.stage_tool!(
        source_path: "tools/clean.rb",
        content: "# frozen_string_literal: true\nclass Clean; def run; 1; rescue StandardError; raise; end; end\n"
      )
      result = described_class.new(config_root: root).call(item: item)
      expect(result).to be_success
      expect(result.value![:"accepted"] || result.value!["accepted"]).to be(true)
    end
  end

  it "rejects forbidden patterns" do
    Dir.mktmpdir do |root|
      staging = Atlas::Supervisor::ToolStagingStore.new(config_root: root)
      item = staging.stage_tool!(
        source_path: "tools/bad.rb",
        content: "# frozen_string_literal: true\nsystem('rm -rf /')\n"
      )
      result = described_class.new(config_root: root).call(item: item)
      expect(result.value![:"accepted"] || result.value!["accepted"]).to be(false)
    end
  end
end

RSpec.describe Atlas::Supervisor::StagingPromotionService do
  let(:db) { Sequel.sqlite(":memory:").tap { |d| Atlas::Supervisor::ImprovementProposalStore.new(d) } }

  it "ingests write_file to tools/ and creates proposal" do
    Dir.mktmpdir do |root|
      service = described_class.new(config_root: root, db: db)
      result = service.ingest_write!(path: "tools/helper.rb", content: "# frozen_string_literal: true\n")
      expect(result).to be_success
      proposal = result.value![:proposal]
      expect(proposal[:kind]).to eq("tool.promote")
    end
  end
end

RSpec.describe Atlas::Supervisor::ApplyProposal do
  let(:db) { Sequel.sqlite(":memory:") }
  let(:store) { Atlas::Supervisor::ImprovementProposalStore.new(db) }

  it "promotes tool when validation accepted" do
    Dir.mktmpdir do |root|
      staging = Atlas::Supervisor::ToolStagingStore.new(config_root: root)
      item = staging.stage_tool!(source_path: "tools/x.rb", content: "# frozen_string_literal: true\n")
      staging.update!(item.id, status: "validated", validation: { "accepted" => true })

      proposal = store.create!(
        session_id: "s1",
        kind: "tool.promote",
        rationale: "promote tool",
        payload: {
          staging_id: item.id,
          validation: { accepted: true }
        }
      )
      result = described_class.new(store: store, config_root: root, staging_store: staging).call(proposal_id: proposal[:id])
      expect(result).to be_success
      expect(File.file?(File.join(root, "tools/x.rb"))).to be(true)
    end
  end

  it "rejects tool.promote without validation" do
    Dir.mktmpdir do |root|
      staging = Atlas::Supervisor::ToolStagingStore.new(config_root: root)
      item = staging.stage_tool!(source_path: "tools/x.rb", content: "# frozen_string_literal: true\n")
      proposal = store.create!(
        session_id: "s1",
        kind: "tool.promote",
        rationale: "promote tool",
        payload: { staging_id: item.id }
      )
      result = described_class.new(store: store, config_root: root, staging_store: staging).call(proposal_id: proposal[:id])
      expect(result).to be_failure
    end
  end
end

RSpec.describe Atlas::Supervisor::PromotedToolsCatalog do
  it "lists promoted tools in summary" do
    Dir.mktmpdir do |root|
      staging = Atlas::Supervisor::ToolStagingStore.new(config_root: root)
      item = staging.stage_tool!(source_path: "tools/a.rb", content: "# frozen_string_literal: true\n")
      staging.update!(item.id, status: "validated", validation: { "accepted" => true })
      staging.promote!(item)
      summary = described_class.new(config_root: root, staging_store: staging).summary
      expect(summary).to include("tool `a`")
    end
  end
end
