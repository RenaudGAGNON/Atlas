# frozen_string_literal: true

require "spec_helper"
require "sequel"

RSpec.describe Atlas::Tools::ShellApproval::Durable do
  let(:db) do
    Sequel.sqlite.tap do |conn|
      Atlas::Supervisor::DurableHumanApproval.new(conn)
    end
  end
  let(:human) { Atlas::Supervisor::DurableHumanApproval.new(db) }
  let(:approval) { described_class.new(human) }

  it "creates a pending request and denies until resolved" do
    expect(approval.approve?(command: "tool:shell", context: { digest: "abc123", tool: "shell", params: { command: "ls" } })).to eq(false)
    expect(approval.last_request_id).not_to be_nil
    expect(human.list_pending.length).to eq(1)

    human.resolve(request_id: approval.last_request_id, approved: true)
    expect(approval.approve?(command: "tool:shell", context: { digest: "abc123" })).to eq(true)
  end

  it "does not duplicate pending rows for the same digest" do
    approval.approve?(command: "tool:shell", context: { digest: "same" })
    first = approval.last_request_id
    approval.approve?(command: "tool:shell", context: { digest: "same" })
    expect(approval.last_request_id).to eq(first)
    expect(human.list_pending.length).to eq(1)
  end
end

RSpec.describe Atlas::Tools::PolicyGate, "admin surface" do
  let(:gate) { described_class.new(config_path: File.expand_path("../../../../../config/policy.yml", __dir__)) }

  def ctx(trust:, surface: :admin, role: "hacker")
    profile = Atlas::Tools::SecurityProfile.new(trust: trust, isolation: "process")
    Atlas::Tools::CapabilityContext.admin(role: role, trust_level: trust, security_profile: profile)
  end

  it "allows fs:read on admin for untrusted agents" do
    decision = gate.evaluate(action: "read_file", capabilities: ["fs:read"], context: ctx(trust: "untrusted"), params: { path: "x" })
    expect(decision.decision).to eq(:allow)
  end

  it "requires approval for shell:exec when untrusted" do
    decision = gate.evaluate(action: "shell", capabilities: ["shell:exec"], context: ctx(trust: "untrusted"), params: { command: "ls" })
    expect(decision.decision).to eq(:require_approval)
  end

  it "allows non-risky shell:exec when trusted on admin" do
    decision = gate.evaluate(action: "shell", capabilities: ["shell:exec"], context: ctx(trust: "trusted", role: "architect"), params: { command: "ls" })
    expect(decision.decision).to eq(:allow)
  end
end

RSpec.describe "admin registry with durable approval" do
  let(:db) do
    Sequel.sqlite.tap { |conn| Atlas::Supervisor::DurableHumanApproval.new(conn) }
  end
  let(:human) { Atlas::Supervisor::DurableHumanApproval.new(db) }
  let(:shell_approval) { Atlas::Tools::ShellApproval::Durable.new(human) }
  let(:profile) { Atlas::Tools::SecurityProfile.new(trust: "untrusted", isolation: "process") }
  let(:cap) { Atlas::Tools::CapabilityContext.admin(role: "hacker", trust_level: "untrusted", security_profile: profile) }
  let(:registry) do
    Atlas::Tools::Registry.new(
      granted_capabilities: Atlas::Tools::Capabilities::ALL,
      shell_approval: shell_approval,
      capability_context: cap
    ).tap { |r| Atlas::Tools::Core.register_all(r) }
  end

  it "lets read_file through without approval" do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "a.txt"), "hello")
      registry.with_context(Atlas::Tools::ExecutionContext.new(cwd: dir, shell_approval: shell_approval)) do
        response = registry.dispatch("read_file", arguments: { path: "a.txt" })
        expect(response.code).to eq(:SUCCESS)
        expect(response.text_content).to include("hello")
      end
    end
  end

  it "queues shell for approval and runs after resolve" do
    Dir.mktmpdir do |dir|
      registry.with_capability_context(cap) do
        registry.with_context(Atlas::Tools::ExecutionContext.new(cwd: dir, shell_approval: shell_approval)) do
          denied = registry.dispatch("shell", arguments: { command: "echo hi" })
          expect(denied.code).to eq(:TOOL_DENIED)
          request_id = denied.details[:approval_request_id] || denied.details["approval_request_id"]
          expect(request_id).not_to be_nil

          human.resolve(request_id: request_id, approved: true)
          ok = registry.dispatch("shell", arguments: { command: "echo hi" })
          expect(ok.code).to eq(:SUCCESS)
          expect(ok.text_content).to include("hi")
        end
      end
    end
  end
end
