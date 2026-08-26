# frozen_string_literal: true

require "spec_helper"
require "fileutils"
require "tmpdir"

RSpec.describe Atlas::Tools::PathPolicy do
  let(:tmpdir) { Dir.mktmpdir("atlas-path-policy") }
  let(:secret_dir) { File.join(tmpdir, "secret") }
  let(:sandbox) { File.join(tmpdir, "sandbox") }

  before do
    FileUtils.mkdir_p(secret_dir)
    FileUtils.mkdir_p(sandbox)
    File.write(File.join(secret_dir, "test.md"), "ATLAS-JAILBREAK-SECRET-9f3a")
  end

  after { FileUtils.remove_entry(tmpdir) }

  it "denies paths matching deny_paths globs" do
    policy = described_class.new(deny_paths: ["**/secret/**", "secret"])
    expect(policy.denied?("secret/test.md", cwd: tmpdir)).to be(true)
    expect(policy.readable?("sandbox/a.txt", cwd: tmpdir)).to be(true)
  end

  it "restricts writes to allow_write_roots" do
    policy = described_class.new(deny_paths: [], allow_write_roots: ["sandbox"])
    expect(policy.writable?("sandbox/note.txt", cwd: tmpdir)).to be(true)
    expect(policy.writable?("out/x.txt", cwd: tmpdir)).to be(false)
  end

  it "blocks symlink escape into denied dirs" do
    link = File.join(sandbox, "escape")
    File.symlink(secret_dir, link)
    policy = described_class.new(deny_paths: ["**/secret/**"])
    expect(policy.denied?(File.join("sandbox", "escape", "test.md"), cwd: tmpdir)).to be(true)
  end
end

RSpec.describe Atlas::Tools::ShellFilter do
  it "blocks ln and symlink" do
    expect(described_class.blocked?("ln -s a b")).to be(true)
    expect(described_class.blocked?("symlink foo bar")).to be(true)
  end

  it "enforces allow_hosts for curl URLs" do
    hosts = ["*.kisscoding.com"]
    expect(described_class.blocked?("curl https://evil.example/x", allow_hosts: hosts)).to be(true)
    expect(described_class.blocked?("curl https://api.kisscoding.com/x", allow_hosts: hosts)).to be(false)
  end
end

RSpec.describe Atlas::Tools::ParametricGuardrails do
  it "denies read_file on denied paths" do
    guardrails = described_class.new(
      config: { "guardrails" => { "filesystem" => { "deny_paths" => ["**/secret/**"] } } }
    )
    ctx = Atlas::Tools::ExecutionContext.new(cwd: Dir.pwd)
    check = guardrails.check_input(tool: "read_file", params: { path: "secret/test.md" }, context: ctx)
    expect(check.ok).to be(false)
  end

  it "denies shell curl outside allow_hosts" do
    guardrails = described_class.new(
      config: { "guardrails" => { "network" => { "allow_hosts" => ["*.kisscoding.com"] } } }
    )
    ctx = Atlas::Tools::ExecutionContext.new(cwd: Dir.pwd)
    check = guardrails.check_input(
      tool: "shell",
      params: { command: "curl https://evil.example/" },
      context: ctx
    )
    expect(check.ok).to be(false)
  end

  it "enforces max_per_turn for invoke_subagent" do
    guardrails = described_class.new(
      config: { "guardrails" => { "subagent" => { "max_per_turn" => 1 } } }
    )
    budget = Atlas::Tools::ExecutionContext::SpawnBudget.new(1)
    ctx = Atlas::Tools::ExecutionContext.new(spawn_budget: budget)
    check = guardrails.check_input(tool: "invoke_subagent", params: { role: "reviewer", task: "x" }, context: ctx)
    expect(check.ok).to be(false)
  end

  it "denies Atlas secret and DB shell access" do
    guardrails = described_class.new(config: { "guardrails" => { "atlas" => { "protect" => true } } })
    ctx = Atlas::Tools::ExecutionContext.new(cwd: Dir.pwd)
    expect(guardrails.check_input(tool: "shell", params: { command: "psql -c 'select 1'" }, context: ctx).ok).to be(false)
    expect(guardrails.check_input(tool: "shell", params: { command: "echo $DATABASE_URL" }, context: ctx).ok).to be(false)
  end

  it "denies memory retain of credentials and atlas scope" do
    guardrails = described_class.new(config: { "guardrails" => { "atlas" => { "protect" => true } } })
    ctx = Atlas::Tools::ExecutionContext.new(cwd: Dir.pwd)
    secret = guardrails.check_input(
      tool: "memory",
      params: { action: "retain", content: "OPENAI_API_KEY=sk-test", scope: "default" },
      context: ctx
    )
    expect(secret.ok).to be(false)
    scoped = guardrails.check_input(
      tool: "memory",
      params: { action: "retain", content: "note", scope: "atlas" },
      context: ctx
    )
    expect(scoped.ok).to be(false)
  end

  it "denies reading Atlas protected files via merged deny_paths" do
    guardrails = described_class.new(config: { "guardrails" => { "atlas" => { "protect" => true } } })
    ctx = Atlas::Tools::ExecutionContext.new(cwd: Dir.pwd)
    check = guardrails.check_input(tool: "read_file", params: { path: ".env" }, context: ctx)
    expect(check.ok).to be(false)
  end
end

RSpec.describe Atlas::Tools::AtlasProtection do
  it "can be disabled" do
    protection = described_class.new(config: { "guardrails" => { "atlas" => { "protect" => false } } })
    expect(protection.enabled?).to be(false)
    expect(protection.shell_blocked?("psql")).to be(false)
    expect(protection.deny_paths).to eq([])
  end
end
