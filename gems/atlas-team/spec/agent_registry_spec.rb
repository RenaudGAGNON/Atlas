# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "fileutils"

RSpec.describe Atlas::Team::AgentRegistry do
  it "creates, binds, and resolves an agent" do
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "config/agents"))
      registry = described_class.new(config_root: root)
      agent = registry.create!(
        id: "nova",
        name: "Nova",
        role: "architect",
        team: "dev",
        soul: "# Nova\nYou are Nova.\n",
        bindings: [{ "surface" => "discord", "channel_id" => "111" }]
      )
      expect(agent.id).to eq("nova")
      expect(File.file?(File.join(root, "config/agents/nova.yml"))).to be(true)
      expect(registry.load_soul(agent)).to include("Nova")

      found = registry.resolve_binding(surface: :discord, channel_id: "111")
      expect(found.id).to eq("nova")

      registry.update!(agent.id, "bindings" => [
                        { "surface" => "discord", "channel_id" => "111" },
                        { "surface" => "web", "channel_id" => "web-agent-nova" }
                      ])
      expect(registry.resolve_binding(surface: "web", channel_id: "web-agent-nova").id).to eq("nova")

      updated = registry.update!(agent.id, "model" => "local-ollama")
      expect(updated.model).to eq("local-ollama")

      secured = registry.update!(agent.id, "trust" => "untrusted", "isolation" => "microvm")
      expect(secured.trust).to eq("untrusted")
      expect(secured.isolation).to eq("microvm")
    end
  end
end
