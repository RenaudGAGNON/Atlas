# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "fileutils"

RSpec.describe Atlas::Tools::Sandbox::KernSandbox do
  it "reports isolation_kind container" do
    expect(described_class.new.isolation_kind).to eq("container")
  end

  it "denies exec when kern binary is missing" do
    sandbox = described_class.new(binary: "kern-binary-that-does-not-exist-atlas")
    # Force available? false
    sandbox.instance_variable_set(:@available, false)
    result = sandbox.exec(command: "echo hi", cwd: Dir.pwd)
    expect(result.ok).to be(false)
    expect(result.reason).to include("kern")
  end
end

RSpec.describe Atlas::Tools::Sandbox::Resolver do
  it "prefers kern for container isolation when available" do
    kern = instance_double(Atlas::Tools::Sandbox::KernSandbox, available?: true, isolation_kind: "container")
    container = instance_double(Atlas::Tools::Sandbox::ContainerSandbox, available?: true, isolation_kind: "container")
    resolver = described_class.new(kern: kern, container: container)
    profile = Atlas::Tools::SecurityProfile.new(trust: "normal", isolation: "container")
    expect(resolver.for_profile(profile)).to eq(kern)
  end
end

RSpec.describe Atlas::Tools::ToolPackLoader do
  it "discovers and registers pack tools from a temp directory" do
    Dir.mktmpdir do |dir|
      pack_root = File.join(dir, "demo")
      FileUtils.mkdir_p(File.join(pack_root, "tools"))
      File.write(File.join(pack_root, "pack.yml"), <<~YAML)
        pack: demo
        version: "0.1.0"
        tools:
          - name: demo.ping
            file: tools/ping.rb
            capabilities: []
      YAML
      File.write(File.join(pack_root, "tools/ping.rb"), <<~RUBY)
        Atlas.tool("demo.ping") do
          description "ping"
          params do
            optional(:msg).maybe(:string)
          end
          execute do |msg: "pong", **_|
            Atlas::Response.text(msg.to_s)
          end
        end
      RUBY

      loader = described_class.new(roots: [dir], enabled_packs: ["demo"])
      packs = loader.discover
      expect(packs.map(&:id)).to eq(["demo"])

      registry = Atlas::Tools::Registry.new(granted_capabilities: Atlas::Tools::Capabilities::ALL)
      loader.register_all!(registry)
      expect(registry.list).to include("demo.ping")
      response = registry.dispatch("demo.ping", arguments: { "msg" => "ok" })
      expect(response.text_content).to eq("ok")
    end
  end
end

RSpec.describe Atlas::Supervisor::RoleToolRegistry do
  it "applies agent tools.allow overlay" do
    base = Atlas::Tools::Boot.default_registry(load_tool_packs: true)
    team = Atlas::Team::TeamRegistry.new
    agent = Atlas::Team::AgentDefinition.new(
      id: "dev",
      role: "developer",
      tools_allow: { "allow" => %w[text.normalize echo], "deny" => [] }
    )
    registry = described_class.new(base_registry: base, team_registry: team)
    filtered = registry.for_role("developer", agent: agent)
    expect(filtered.list).to include("text.normalize", "echo")
    expect(filtered.list).not_to include("shell")
  end
end
