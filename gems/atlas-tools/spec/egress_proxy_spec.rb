# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "fileutils"

RSpec.describe Atlas::Tools::NetworkProfile do
  it "loads deny-all" do
    profile = described_class.load("deny-all")
    expect(profile.deny_all).to be(true)
    expect(profile.host_allowed?("github.com")).to be(false)
  end

  it "loads dev-egress allowlist" do
    Dir.mktmpdir do |root|
      dir = File.join(root, "config/network_profiles")
      FileUtils.mkdir_p(dir)
      File.write(File.join(dir, "dev-egress.yml"), <<~YAML)
        network_profile:
          id: dev-egress
          allow_hosts: [github.com, rubygems.org]
      YAML
      profile = described_class.load("dev-egress", config_root: root)
      expect(profile.host_allowed?("github.com")).to be(true)
      expect(profile.host_allowed?("evil.example")).to be(false)
    end
  end
end

RSpec.describe Atlas::Tools::EgressProxy do
  it "audits deny decisions" do
    events = []
    proxy = described_class.new(profile: Atlas::Tools::NetworkProfile.deny_all_profile, audit: ->(e) { events << e })
    expect(proxy.allow?("example.com")).to be(false)
    expect(events.last.decision).to eq(:deny)
  end
end
