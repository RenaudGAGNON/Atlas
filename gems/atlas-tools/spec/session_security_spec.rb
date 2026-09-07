# frozen_string_literal: true

require "spec_helper"
require "socket"

RSpec.describe Atlas::Tools::SessionSecurity do
  it "builds a security stack with taint and sanitized broker" do
    stack = described_class.build(surface: :cli)
    expect(stack[:security_profile].trust).to eq("trusted")
    expect(stack[:taint_tracker]).to be_a(Atlas::Tools::TaintTracker)
    expect(stack[:credential_broker]).to be_a(Atlas::Tools::CredentialBrokers::DenyAllBroker)
    expect(stack[:sandbox_runner]).to respond_to(:exec)
    expect(stack[:isolation]).to include("mode" => a_string_matching(/\A(host|process|container|firecracker)\z/))
  end

  it "maps microvm isolation to firecracker mode" do
    runner = Atlas::Tools::Sandbox::MicrovmSandbox.new
    profile = Atlas::Tools::SecurityProfile.new(isolation: "microvm")
    expect(described_class.effective_mode(runner, profile: profile)).to eq("firecracker")
  end

  it "strips secret env keys from host env" do
    ENV["OPENROUTER_API_KEY"] = "should-not-leak"
    env = described_class.sanitize_host_env("PATH" => "/bin")
    expect(env["OPENROUTER_API_KEY"]).to be_nil
    expect(env["PATH"]).to eq("/bin")
  ensure
    ENV.delete("OPENROUTER_API_KEY")
  end

  it "applies read-only write roots" do
    profile = Atlas::Tools::SecurityProfile.new(permission_preset: "read-only")
    policy = described_class.merge_path_policy(Atlas::Tools::PathPolicy.open, profile, Dir.pwd)
    expect(policy.writable?("README.md", cwd: Dir.pwd)).to be(false)
  end
end

RSpec.describe Atlas::Tools::Egress::HttpProxy do
  it "denies hosts outside the profile allowlist" do
    profile = Atlas::Tools::NetworkProfile.new(id: "test", allow_hosts: ["example.com"], deny_all: false)
    # pick a free port
    port = Addrinfo.tcp("127.0.0.1", 0).bind { |s| s.local_address.ip_port }
    proxy = described_class.new(profile: profile, port: port)
    proxy.start
    sleep 0.05

    socket = TCPSocket.new("127.0.0.1", port)
    socket.print "GET http://evil.test/ HTTP/1.1\r\nHost: evil.test\r\n\r\n"
    response = socket.read
    socket.close
    expect(response).to include("403")
  ensure
    proxy&.stop
  end
end

RSpec.describe Atlas::Tools::Sandbox::HostRunner do
  it "does not pass API keys into the child environment" do
    ENV["OPENROUTER_API_KEY"] = "leak-me"
    result = described_class.new.exec(command: "echo $OPENROUTER_API_KEY", cwd: Dir.pwd)
    expect(result.ok).to be(true)
    expect(result.stdout.strip).to eq("")
  ensure
    ENV.delete("OPENROUTER_API_KEY")
  end
end
