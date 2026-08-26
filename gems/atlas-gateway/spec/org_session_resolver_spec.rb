# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "fileutils"

RSpec.describe Atlas::Gateway::OrgSessionResolver do
  it "prefers agent channel binding over org service" do
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "config"))
      File.write(File.join(root, "config/org.yml"), <<~YAML)
        org:
          services:
            - id: dev
              team: dev
              orchestrator_role: architect
              discord_channels: ["999"]
      YAML
      FileUtils.mkdir_p(File.join(root, "config/agents"))
      agents = Atlas::Team::AgentRegistry.new(config_root: root)
      agents.create!(
        id: "bound",
        role: "rex",
        team: "improvement",
        soul: "soul",
        bindings: [{ "surface" => "discord", "channel_id" => "999" }]
      )
      sessions = Atlas::Gateway::SessionRegistry.new
      resolver = described_class.new(
        org_registry: Atlas::Team::OrgRegistry.new(config_root: root),
        session_registry: sessions,
        agent_registry: agents,
        surface: :discord
      )
      owner = resolver.resolve(user_id: "u1", channel_id: "999")
      expect(owner[:agent_id]).to eq("bound")
      expect(owner[:role]).to eq("rex")
      expect(owner[:memory_scope]).to eq("agent:bound")
    end
  end
end
