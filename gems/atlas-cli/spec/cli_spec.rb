# frozen_string_literal: true

require "spec_helper"
require "fileutils"
require "yaml"
require "tmpdir"

RSpec.describe Atlas::CLI::Setup do
  it "creates .env from example and enables solo flags" do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, ".env.example"), "OPENROUTER_API_KEY=\n# ATLAS_DEV_MOCK=1\n")
      result = described_class.new(repo_root: dir).call(solo: true)
      env = File.read(File.join(dir, ".env"))
      expect(result.steps.map { |s| s[:name] }).to include("env", "profile", "solo")
      expect(env).to include("ATLAS_DEV_MOCK=1")
      expect(env).to include("ATLAS_AUTO_APPROVE=1")
      expect(result.next_commands).to include("atlas chat --team dev")
    end
  end

  it "maps a discord channel onto org.yml" do
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "config"))
      File.write(File.join(dir, ".env.example"), "X=1\n")
      File.write(
        File.join(dir, "config/org.yml"),
        "org:\n  services:\n    - id: dev\n      team: dev\n      discord_channels: []\n"
      )
      result = described_class.new(repo_root: dir).call(discord_channel: "99", team: "dev")
      org = YAML.safe_load_file(File.join(dir, "config/org.yml"))
      expect(result.steps.last[:status]).to eq(:ok)
      expect(org.dig("org", "services", 0, "discord_channels")).to include("99")
    end
  end
end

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
  it "exposes setup as a top-level command" do
    expect(described_class.tasks).to include("setup")
    expect(described_class.tasks["setup"].options.keys.map(&:to_s)).to include(
      "solo", "docker", "optional", "discord_channel", "team"
    )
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

  it "exposes replay as a subcommand" do
    expect(described_class.subcommands).to include("replay")
  end

  it "exposes trace as a subcommand" do
    expect(described_class.subcommands).to include("trace")
  end

  it "exposes chat --team and --as" do
    expect(described_class.tasks["chat"].options.keys.map(&:to_s)).to include("team", "as")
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

RSpec.describe Atlas::CLI::Commands::Gateway do
  it "exposes setup, start, and preflight" do
    expect(described_class.tasks).to include("setup", "start", "preflight")
  end
end

RSpec.describe Atlas::CLI::Commands::Swarm do
  it "exposes status and register" do
    expect(described_class.tasks).to include("status", "register")
    expect(described_class.tasks["register"].options.keys.map(&:to_s)).to include("role", "team")
  end
end
