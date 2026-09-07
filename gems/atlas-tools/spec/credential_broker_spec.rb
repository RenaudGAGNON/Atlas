# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Tools::CredentialBrokers::DenyAllBroker do
  it "denies mint by default" do
    result = described_class.new.mint(scope: "git:repo-write", action_digest: "x", agent_id: "dev")
    expect(result[:ok]).to be(false)
  end
end

RSpec.describe Atlas::Tools::CredentialBrokers::EnvBroker do
  around do |example|
    previous = ENV["GITHUB_TOKEN"]
    ENV["GITHUB_TOKEN"] = "test-token-not-real"
    example.run
  ensure
    if previous
      ENV["GITHUB_TOKEN"] = previous
    else
      ENV.delete("GITHUB_TOKEN")
    end
  end

  it "mints when env secret present and scope allowed" do
    broker = described_class.new(allowed_scopes: ["git:repo-write"])
    result = broker.mint(scope: "git:repo-write", action_digest: "abc", agent_id: "developer")
    expect(result[:ok]).to be(true)
    expect(result[:handle].scope).to eq("git:repo-write")
    proxied = broker.proxy(kind: "git", params: { action: "push" }, handle: result[:handle])
    expect(proxied[:ok]).to be(true)
  end

  it "denies unknown scope" do
    broker = described_class.new(allowed_scopes: ["git:repo-write"])
    result = broker.mint(scope: "aws:admin", action_digest: "x", agent_id: "developer")
    expect(result[:ok]).to be(false)
  end
end
