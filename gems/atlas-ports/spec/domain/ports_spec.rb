# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Ports::MemoryStore do
  let(:store) do
    Class.new do
      include Atlas::Ports::MemoryStore
    end.new
  end

  it "raises NotImplementedError for recall" do
    expect { store.recall(query: "q", scope: :mission) }.to raise_error(NotImplementedError)
  end
end

RSpec.describe Atlas::Ports::HumanApproval do
  let(:approval) do
    Class.new do
      include Atlas::Ports::HumanApproval
    end.new
  end

  it "raises NotImplementedError for request" do
    expect { approval.request(action: "deploy", context: {}) }.to raise_error(NotImplementedError)
  end
end

RSpec.describe Atlas::Ports::DecisionGraphStore do
  let(:store) do
    Class.new do
      include Atlas::Ports::DecisionGraphStore
    end.new
  end

  it "raises NotImplementedError for sync_decision" do
    expect { store.sync_decision(decision: {}) }.to raise_error(NotImplementedError)
  end
end
