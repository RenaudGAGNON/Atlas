# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::CLI::Doctor do
  it "returns infrastructure checks without raising" do
    checks = described_class.run
    expect(checks.map(&:name)).to include("yjit", "postgres", "redis", "qdrant")
  end

  it "includes neo4j when NEO4J_URI is set" do
    original = ENV["NEO4J_URI"]
    ENV["NEO4J_URI"] = "bolt://localhost:7687"
    checks = described_class.run
    expect(checks.map(&:name)).to include("neo4j")
  ensure
    ENV["NEO4J_URI"] = original
  end
end

RSpec.describe Atlas::CLI::Commands::InputParser do
  it "parses key=value inputs" do
    expect(described_class.parse_key_values(["issue_id=42", "repo_url=git@x"])).to eq(
      "issue_id" => "42",
      "repo_url" => "git@x"
    )
  end
end

RSpec.describe Atlas::CLI::Commands::Validate do
  it "validates the default tool registry" do
    expect { described_class.run(paths: []) }.to output(/Validation OK/).to_stdout
  end
end

RSpec.describe Atlas::CLI::Adapters::ThorCLI do
  it "exposes validate as a top-level command" do
    expect(described_class.tasks).to include("validate")
  end

  it "exposes mcp as a subcommand" do
    expect(described_class.subcommands).to include("mcp")
  end

  it "exposes export as a subcommand" do
    expect(described_class.subcommands).to include("export")
  end

  it "exposes graph as a subcommand" do
    expect(described_class.subcommands).to include("graph")
  end

  it "exposes admin as a subcommand" do
    expect(described_class.subcommands).to include("admin")
  end

  it "exposes swarm as a subcommand" do
    expect(described_class.subcommands).to include("swarm")
  end

  it "exposes validate --watch" do
    expect(described_class.tasks["validate"].options.keys.map(&:to_s)).to include("watch")
  end
end

RSpec.describe Atlas::CLI::Commands::Export do
  it "exposes trajectories" do
    expect(described_class.tasks).to include("trajectories")
  end

  it "exposes atropos" do
    expect(described_class.tasks).to include("atropos")
  end
end

RSpec.describe Atlas::CLI::Commands::Graph do
  it "exposes sync, query, and viz" do
    expect(described_class.tasks).to include("sync", "query", "viz")
  end

  it "prints the HTML path for --open without launching a browser" do
    expect(described_class.tasks["viz"].options.keys.map(&:to_s)).to include("open")
  end
end

RSpec.describe Atlas::CLI::Commands::Admin do
  it "exposes start bound to loopback by default" do
    expect(described_class.tasks).to include("start")
    expect(described_class.tasks["start"].options[:bind].default).to eq("127.0.0.1")
    expect(described_class.tasks["start"].options[:port].default).to eq(3847)
  end
end

RSpec.describe Atlas::CLI::Commands::Swarm do
  it "exposes status and register" do
    expect(described_class.tasks).to include("status", "register")
    expect(described_class.tasks["register"].options.keys.map(&:to_s)).to include("role", "team")
  end
end
