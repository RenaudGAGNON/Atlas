# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "fileutils"

RSpec.describe Atlas::Runtime::LlmConfig do
  it "loads providers and models from llm.yml" do
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "config"))
      File.write(
        File.join(root, "config/llm.yml"),
        <<~YAML
          llm:
            providers:
              ollama:
                label: Ollama
                base_url: http://127.0.0.1:11434/v1
                api_key: ollama
            models:
              qwen:
                label: Qwen
                provider: ollama
                model: qwen2.5:7b
        YAML
      )

      cfg = described_class.load(config_root: root)
      expect(cfg.dig("providers", "ollama", "base_url")).to include("11434")
      expect(cfg.dig("models", "qwen", "model")).to eq("qwen2.5:7b")
    end
  end
end

RSpec.describe Atlas::Runtime::ModelResolver do
  it "resolves a model preset via its provider" do
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "config"))
      File.write(
        File.join(root, "config/llm.yml"),
        <<~YAML
          llm:
            providers:
              ollama:
                label: Ollama
                base_url: http://127.0.0.1:11434/v1
                api_key: ollama
            models:
              qwen:
                label: Qwen
                provider: ollama
                model: qwen2.5:7b
        YAML
      )

      resolver = described_class.new(config_root: root)
      resolved = resolver.resolve("qwen")
      expect(resolved.model).to eq("qwen2.5:7b")
      expect(resolved.provider).to be_a(Atlas::Runtime::OpenaiProvider)
      expect(resolved.provider_id).to eq("ollama")
    end
  end

  it "passes through raw model names to the default provider" do
    resolver = described_class.new
    resolved = resolver.resolve("openai/gpt-4o")
    expect(resolved.model).to eq("openai/gpt-4o")
    expect(resolved.id).to be_nil
  end
end
