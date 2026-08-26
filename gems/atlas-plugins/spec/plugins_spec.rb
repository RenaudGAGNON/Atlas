# frozen_string_literal: true

require "spec_helper"
require "atlas/plugin/hermes_fc"
require "atlas/plugin/caveman"

RSpec.describe Atlas::Plugin do
  it "registers plugins with ordered hooks" do
    described_class.reset!
    described_class.register :test do |ctx|
      ctx.hooks :pre_llm_call, ->(payload) { payload.merge(tag: "a") }
    end

    result = described_class.registry.run_hook(:pre_llm_call, { messages: [] })
    expect(result[:tag]).to eq("a")
  end
end

RSpec.describe Atlas::Plugin::HermesFc::ParseToolCalls do
  it "parses Hermes XML tool calls" do
    content = <<~XML
      <tool_call><name>echo</name><arguments>{"message":"hi"}</arguments></tool_call>
    XML
    result = described_class.call(content: content)
    expect(result[:tool_calls].first[:name]).to eq("echo")
  end
end

RSpec.describe Atlas::Plugin::Caveman::CompressMetadata do
  it "reduces volatile metadata by at least 30 percent on fixture" do
    fixture = {
      messages: [
        {
          role: :tool,
          content: {
            text: "ok",
            details: { "request_id" => "x" * 200, "metadata" => { "trace" => "y" * 200 } }
          }.to_json
        }
      ]
    }

    before_size = fixture[:messages].first[:content].bytesize
    result = described_class.call(fixture)
    after_size = result[:messages].first[:content].bytesize
    reduction = 1.0 - (after_size.to_f / before_size)
    expect(reduction).to be >= 0.30
  end
end

RSpec.describe Atlas::Plugins::Loader do
  it "loads bundled plugin manifests" do
    loader = described_class.new
    manifests = loader.discover
    names = manifests.map { |m| m[:name] }
    expect(names).to include("hermes-fc", "caveman", "codegraph")
  end

  it "parses extended plugin.yaml fields" do
    require "tmpdir"
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "plugin.yaml"), <<~YAML)
        name: fixture-plugin
        version: 0.0.1
        entrypoint: missing.rb
        hooks: []
        tools: [echo]
        skills: [skills]
        mcp:
          - name: demo
        gateway: null
        capabilities:
          - fs:read
      YAML

      manifests = described_class.new(paths: [dir]).discover
      expect(manifests.length).to eq(1)
      m = manifests.first
      expect(m[:tools]).to eq(["echo"])
      expect(m[:skills]).to eq(["skills"])
      expect(m[:capabilities]).to eq(["fs:read"])
      expect(m[:mcp].first[:name]).to eq("demo")
    end
  end
end

RSpec.describe Atlas::Runtime::ReloadSubscriber do
  it "drains pending reloads between turns" do
    reloaded = []
    subscriber = described_class.new(on_reload: ->(kind) { reloaded << kind })
    subscriber.enqueue_reload(kind: "tools")
    subscriber.drain_between_turns!
    expect(reloaded).to eq(["tools"])
  end
end
