# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Tools::Sandbox::Resolver do
  it "returns process runner for process isolation" do
    resolver = described_class.new
    runner = resolver.for_profile(Atlas::Tools::SecurityProfile.new(isolation: "process"))
    expect(runner.isolation_kind).to eq("process")
    expect(runner.available?).to be(true)
  end

  it "selects container backend or fail-closes with real ContainerSandbox" do
    container = Atlas::Tools::Sandbox::ContainerSandbox.new
    kern = Atlas::Tools::Sandbox::KernSandbox.new
    kern.instance_variable_set(:@available, false)
    resolver = described_class.new(container: container, kern: kern)
    runner = resolver.for_profile(Atlas::Tools::SecurityProfile.new(trust: "normal", isolation: "container"))
    if container.available?
      expect(runner.isolation_kind).to eq("container")
    else
      result = runner.exec(command: "echo hi", cwd: Dir.pwd)
      expect(result.ok).to be(false)
      expect(result.reason).to match(/unavailable|refused/i)
    end
  end

  it "selects microvm backend or fail-closes with real MicrovmSandbox" do
    microvm = Atlas::Tools::Sandbox::MicrovmSandbox.new
    resolver = described_class.new(microvm: microvm)
    runner = resolver.for_profile(
      Atlas::Tools::SecurityProfile.new(trust: "untrusted", isolation: "microvm")
    )
    if microvm.available?
      expect(runner.isolation_kind).to eq("microvm")
    else
      result = runner.exec(command: "id", cwd: Dir.pwd)
      expect(result.ok).to be(false)
      expect(result.reason).to match(/unavailable|refused|microvm/i)
    end
  end
end

RSpec.describe Atlas::Tools::Sandbox::HostRunner do
  it "executes a command" do
    result = described_class.new.exec(command: "echo atlas-sandbox", cwd: Dir.pwd)
    expect(result.ok).to be(true)
    expect(result.stdout).to include("atlas-sandbox")
  end
end
