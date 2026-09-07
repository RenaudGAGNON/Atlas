# frozen_string_literal: true

require "spec_helper"
require "tmpdir"

RSpec.describe Atlas::Tools::Sandbox::MicrovmSandbox do
  subject(:sandbox) { described_class.new }

  it "reports missing KVM/binaries honestly via missing_requirements" do
    miss = sandbox.missing
    expect(miss).to be_an(Array)
    unless sandbox.available?
      expect(miss).not_to be_empty
      result = sandbox.exec(command: "echo should-not-run", cwd: Dir.pwd)
      expect(result.ok).to be(false)
      expect(result.reason).to match(/microvm unavailable/i)
    end
  end

  it "never falls back to host shell when unavailable" do
    skip "microVM is available on this host" if sandbox.available?

    marker = "ATLAS-FC-HOST-LEAK-#{Process.pid}"
    File.write("/tmp/#{marker}", "host")
    result = sandbox.exec(command: "cat /tmp/#{marker}", cwd: Dir.pwd)
    expect(result.ok).to be(false)
  ensure
    FileUtils.rm_f("/tmp/#{marker}") if defined?(marker) && marker
  end
end

RSpec.describe Atlas::Tools::Sandbox::FirecrackerConfig do
  it "loads defaults and expands paths" do
    cfg = described_class.load
    expect(cfg.kernel).to include("vmlinux")
    expect(cfg.rootfs).to include("rootfs")
    expect(cfg.firecracker_bin).to include("firecracker")
  end
end

# Real Firecracker boot — requires install + /dev/kvm.
# Run: bin/install-firecracker && ATLAS_LIVE_FIRECRACKER=1 bundle exec rspec this file
RSpec.describe "Firecracker live microVM", :live_firecracker do
  before do
    skip "set ATLAS_LIVE_FIRECRACKER=1" unless ENV["ATLAS_LIVE_FIRECRACKER"] == "1"
  end

  it "executes a command inside a real microVM" do
    sandbox = Atlas::Tools::Sandbox::MicrovmSandbox.new
    unless sandbox.available?
      skip "Firecracker not ready: #{sandbox.missing.join(', ')} (run bin/install-firecracker)"
    end

    Dir.mktmpdir("atlas-fc-live-") do |dir|
      File.write(File.join(dir, "note.txt"), "from-host")
      result = sandbox.exec(command: "cat note.txt && echo FC_OK", cwd: dir)
      expect(result.ok).to eq(true), -> { result.reason }
      expect(result.stdout).to include("from-host")
      expect(result.stdout).to include("FC_OK")
      expect(result.exit_status).to eq(0)
    end
  end
end
