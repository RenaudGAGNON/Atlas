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

RSpec.describe Atlas::Ports::HookRunner do
  let(:runner) do
    Class.new do
      include Atlas::Ports::HookRunner
    end.new
  end

  it "raises NotImplementedError for emit" do
    expect { runner.emit(event: "pre_tool_use", payload: {}) }.to raise_error(NotImplementedError)
  end
end

RSpec.describe Atlas::Ports::ChannelAdapter do
  let(:adapter) do
    Class.new do
      include Atlas::Ports::ChannelAdapter
    end.new
  end

  it "raises NotImplementedError for start" do
    expect { adapter.start }.to raise_error(NotImplementedError)
  end
end

RSpec.describe Atlas::Ports::ChannelAuth do
  let(:auth) do
    Class.new do
      include Atlas::Ports::ChannelAuth
    end.new
  end

  it "raises NotImplementedError for authorized?" do
    expect { auth.authorized?(user_id: "u1") }.to raise_error(NotImplementedError)
  end
end

RSpec.describe Atlas::Ports::SpanExporter do
  let(:exporter) do
    Class.new do
      include Atlas::Ports::SpanExporter
    end.new
  end

  it "raises NotImplementedError for export" do
    expect { exporter.export(span: {}) }.to raise_error(NotImplementedError)
  end
end

RSpec.describe Atlas::Ports::AdminExtension do
  let(:ext) do
    Class.new do
      include Atlas::Ports::AdminExtension
    end.new
  end

  it "raises NotImplementedError for menu_items" do
    expect { ext.menu_items }.to raise_error(NotImplementedError)
  end
end

RSpec.describe Atlas::Ports::ConversationStore do
  let(:store) do
    Class.new do
      include Atlas::Ports::ConversationStore
    end.new
  end

  it "raises NotImplementedError for find_or_create_thread!" do
    expect do
      store.find_or_create_thread!(surface: "web", user_id: "u", channel_id: "c")
    end.to raise_error(NotImplementedError)
  end
end

RSpec.describe Atlas::Ports::SandboxRunner do
  let(:runner) do
    Class.new do
      include Atlas::Ports::SandboxRunner
    end.new
  end

  it "raises NotImplementedError for exec" do
    expect { runner.exec(command: "true", cwd: ".") }.to raise_error(NotImplementedError)
  end
end

RSpec.describe Atlas::Ports::CredentialBroker do
  let(:broker) do
    Class.new do
      include Atlas::Ports::CredentialBroker
    end.new
  end

  it "raises NotImplementedError for mint" do
    expect { broker.mint(scope: "git:repo-write", action_digest: "x", agent_id: "a") }.to raise_error(NotImplementedError)
  end
end

RSpec.describe Atlas::Ports::SpeechToText do
  let(:stt) do
    Class.new do
      include Atlas::Ports::SpeechToText
    end.new
  end

  it "raises NotImplementedError for transcribe" do
    expect { stt.transcribe(audio: "x", filename: "a.ogg") }.to raise_error(NotImplementedError)
  end
end

RSpec.describe Atlas::Ports::VisionLanguage do
  let(:vision) do
    Class.new do
      include Atlas::Ports::VisionLanguage
    end.new
  end

  it "raises NotImplementedError for describe" do
    expect { vision.describe(image: "x", filename: "a.png") }.to raise_error(NotImplementedError)
  end
end

RSpec.describe Atlas::Ports::DecisionEngine do
  let(:engine) do
    Class.new do
      include Atlas::Ports::DecisionEngine
    end.new
  end

  it "raises NotImplementedError for decide" do
    expect { engine.decide(state: {}, questions: {}) }.to raise_error(NotImplementedError)
  end
end
