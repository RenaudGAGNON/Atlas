# frozen_string_literal: true

require "spec_helper"

RSpec.describe Atlas::Runtime::StateMachine do
  subject(:fsm) { described_class.new }

  it "starts in idle" do
    expect(fsm.state).to eq(:idle)
    expect(fsm).to be_idle
  end

  describe "legal transitions" do
    it "walks the happy path through a tool loop" do
      expect(fsm.transition!(:begin_turn)).to include(to: :assembling)
      expect(fsm.transition!(:context_assembled)).to include(to: :calling_llm)
      expect(fsm.transition!(:stream_complete)).to include(to: :parsing)
      expect(fsm.transition!(:tool_calls_parsed)).to include(to: :executing_tools)
      expect(fsm.transition!(:tools_executed)).to include(to: :calling_llm)
      expect(fsm.transition!(:stream_complete)).to include(to: :parsing)
      expect(fsm.transition!(:response_ready)).to include(to: :persisting)
      expect(fsm.transition!(:turn_persisted)).to include(to: :idle)
    end

    it "interrupts from calling_llm back to idle" do
      fsm.transition!(:begin_turn)
      fsm.transition!(:context_assembled)
      expect(fsm.transition!(:interrupted)).to include(to: :idle)
    end
  end

  describe "illegal transitions" do
    it "rejects idle → calling_llm" do
      expect { fsm.transition!(:context_assembled) }
        .to raise_error(Atlas::Runtime::IllegalTransitionError, /idle \+ context_assembled/)
    end

    it "rejects parsing → idle" do
      fsm.transition!(:begin_turn)
      fsm.transition!(:context_assembled)
      fsm.transition!(:stream_complete)
      expect { fsm.transition!(:turn_persisted) }
        .to raise_error(Atlas::Runtime::IllegalTransitionError)
    end
  end
end
