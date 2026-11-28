# frozen_string_literal: true

require "spec_helper"
require "json"

RSpec.describe Atlas::Router::JevLikeEngine do
  let(:complete) do
    lambda { |messages:, model:|
      expect(model).to eq("local-model")
      expect(messages.first[:role]).to eq(:system)
      user = JSON.parse(messages.last[:content])
      expect(user["questions"]["intent"]["type"]).to eq("choice")
      {
        content: {
          answers: {
            intent: {
              choice: "command",
              confidence: 0.91,
              probabilities: { command: 0.91, question: 0.09 }
            },
            run_agent: { noul: 0.88 }
          }
        }.to_json
      }
    }
  end

  subject(:engine) { described_class.new(complete: complete, model: "local-model") }

  it "returns typed Choice and Noul answers" do
    result = engine.decide(
      state: { user_message: "deploy staging" },
      questions: {
        intent: Atlas::Router::DecisionQuestions::Choice.new(
          instructions: "intent",
          criteria: { "command" => "do something", "question" => "ask" }
        ),
        run_agent: Atlas::Router::DecisionQuestions::Noul.new(instructions: "run?")
      }
    )

    expect(result.choice("intent")).to eq("command")
    expect(result.confidence("intent")).to be_within(0.01).of(0.91)
    expect(result.noul("run_agent")).to be_within(0.01).of(0.88)
    expect(result.model).to eq("local-model")
  end

  it "rejects choices outside criteria" do
    bad = lambda { |**|
      { content: { answers: { intent: { choice: "nope", confidence: 1.0 } } }.to_json }
    }
    engine = described_class.new(complete: bad, model: "m")
    expect do
      engine.decide(
        state: "x",
        questions: {
          intent: Atlas::Router::DecisionQuestions::Choice.new(
            instructions: "i",
            criteria: { "command" => "c" }
          )
        }
      )
    end.to raise_error(Atlas::Router::Error, /invalid choice/)
  end
end

RSpec.describe Atlas::Router::TurnGate do
  let(:engine) do
    Class.new do
      include Atlas::Ports::DecisionEngine

      def initialize(answers)
        @answers = answers
      end

      def decide(**)
        Atlas::Router::DecisionResult.new(answers: @answers, model: "m")
      end
    end
  end

  it "runs Turn when addressed + run_agent are high" do
    gate = described_class.new(
      engine: engine.new(
        "addressed" => Atlas::Router::DecisionResult::NoulAnswer.new(noul: 0.9),
        "intent" => Atlas::Router::DecisionResult::ChoiceAnswer.new(
          choice: "command", probabilities: {}, confidence: 0.8
        ),
        "run_agent" => Atlas::Router::DecisionResult::NoulAnswer.new(noul: 0.9)
      )
    )
    result = gate.call(user_message: "fix the bug", surface: :discord)
    expect(result).to be_success
    expect(result.value!).to be_run
  end

  it "skips ambient chatter" do
    gate = described_class.new(
      engine: engine.new(
        "addressed" => Atlas::Router::DecisionResult::NoulAnswer.new(noul: 0.1),
        "intent" => Atlas::Router::DecisionResult::ChoiceAnswer.new(
          choice: "chitchat", probabilities: {}, confidence: 0.5
        ),
        "run_agent" => Atlas::Router::DecisionResult::NoulAnswer.new(noul: 0.1)
      )
    )
    expect(gate.call(user_message: "lol").value!).to be_skip
  end

  it "stops on stop intent when confidence is high enough" do
    gate = described_class.new(
      engine: engine.new(
        "addressed" => Atlas::Router::DecisionResult::NoulAnswer.new(noul: 0.9),
        "intent" => Atlas::Router::DecisionResult::ChoiceAnswer.new(
          choice: "stop", probabilities: {}, confidence: 0.95
        ),
        "run_agent" => Atlas::Router::DecisionResult::NoulAnswer.new(noul: 0.2)
      )
    )
    expect(gate.call(user_message: "stop").value!).to be_stop
  end

  it "does not stop on low-confidence stop intent" do
    gate = described_class.new(
      engine: engine.new(
        "addressed" => Atlas::Router::DecisionResult::NoulAnswer.new(noul: 0.9),
        "intent" => Atlas::Router::DecisionResult::ChoiceAnswer.new(
          choice: "stop", probabilities: {}, confidence: 0.12
        ),
        "run_agent" => Atlas::Router::DecisionResult::NoulAnswer.new(noul: 0.9)
      )
    )
    expect(gate.call(user_message: "fix it").value!).to be_run
  end
end

RSpec.describe Atlas::Router::JevLikeClassifier do
  it "maps choice answers to task_role / task_type" do
    engine = Class.new do
      include Atlas::Ports::DecisionEngine
      def decide(**)
        Atlas::Router::DecisionResult.new(
          answers: {
            "task_role" => Atlas::Router::DecisionResult::ChoiceAnswer.new(
              choice: "developer", probabilities: {}, confidence: 0.7
            ),
            "task_type" => Atlas::Router::DecisionResult::ChoiceAnswer.new(
              choice: "summarize", probabilities: {}, confidence: 0.6
            )
          },
          model: "m"
        )
      end
    end.new

    classifier = described_class.new(engine: engine)
    picked = classifier.call(
      task: { objective: "summarize diff" },
      labels: { task_roles: %w[developer reviewer], task_types: %w[summarize] }
    )
    expect(picked).to eq(task_role: "developer", task_type: "summarize")
  end

  it "drops low-confidence labels" do
    engine = Class.new do
      include Atlas::Ports::DecisionEngine
      def decide(**)
        Atlas::Router::DecisionResult.new(
          answers: {
            "task_role" => Atlas::Router::DecisionResult::ChoiceAnswer.new(
              choice: "developer", probabilities: {}, confidence: 0.2
            )
          },
          model: "m"
        )
      end
    end.new

    classifier = described_class.new(engine: engine, confidence_min: 0.45)
    expect(classifier.call(task: {}, labels: { task_roles: %w[developer] })).to be_nil
  end
end

RSpec.describe Atlas::Router::DecideBatch do
  it "annotates items and applies keep_if filter" do
    engine = Class.new do
      include Atlas::Ports::DecisionEngine
      def decide(state:, **)
        text = state.is_a?(Hash) ? state["text"].to_s : ""
        noul = text.include?("keep") ? 0.9 : 0.1
        Atlas::Router::DecisionResult.new(
          answers: {
            "keep" => Atlas::Router::DecisionResult::NoulAnswer.new(noul: noul)
          },
          model: "jev"
        )
      end
    end.new

    batch = described_class.new(engine: engine)
    result = batch.call(
      items: [
        { "id" => "1", "text" => "please keep this" },
        { "id" => "2", "text" => "drop me" }
      ],
      questions: {
        "keep" => { "type" => "noul", "instructions" => "Keep?" }
      },
      filter: { "keep_if" => { "keep" => { "gte" => 0.6 } } }
    )
    expect(result).to be_success
    expect(result.value!["kept"].map { |i| i["id"] }).to eq(%w[1])
    expect(result.value!["dropped"].map { |i| i["id"] }).to eq(%w[2])
  end
end

RSpec.describe Atlas::Router::DecisionFactory do
  it "loads decision.yml defaults from the repo" do
    cfg = described_class.load_config(config_root: File.expand_path("../../..", __dir__))
    expect(cfg.enabled).to be(true)
    expect(cfg.model_ref).to eq("jev-classifier")
    expect(cfg.api).to eq("systemone")
    expect(cfg.turn_gate_enabled).to be(true)
  end
end

RSpec.describe Atlas::Router::SystemOneEngine do
  it "parses a native /v1/systemone response" do
    fake_http = Module.new do
      define_singleton_method(:start) do |*_args, **_kwargs, &block|
        client = Object.new
        client.define_singleton_method(:request) do |_req|
          body = {
            "model" => "jev-classifier",
            "answers" => {
              "intent" => {
                "type" => "choice",
                "choice" => "command",
                "confidence" => 0.82,
                "probabilities" => { "command" => 0.82, "question" => 0.18 }
              },
              "run_agent" => { "type" => "noul", "noul" => 0.91 }
            }
          }
          response = Object.new
          response.define_singleton_method(:is_a?) { |klass| klass == Net::HTTPSuccess }
          response.define_singleton_method(:body) { body.to_json }
          response
        end
        block.call(client)
      end
    end

    engine = described_class.new(
      base_url: "http://127.0.0.1:8089/v1",
      model: "jev-classifier",
      http: fake_http
    )
    result = engine.decide(
      state: { user_message: "fix auth" },
      questions: {
        intent: Atlas::Router::DecisionQuestions::Choice.new(
          instructions: "i",
          criteria: { "command" => "c", "question" => "q" }
        ),
        run_agent: Atlas::Router::DecisionQuestions::Noul.new(instructions: "r")
      }
    )
    expect(result.choice("intent")).to eq("command")
    expect(result.noul("run_agent")).to be_within(0.01).of(0.91)
  end
end

RSpec.describe Atlas::Router::ResolveModel do
  it "uses a JevLikeClassifier when injected" do
    engine = Class.new do
      include Atlas::Ports::DecisionEngine
      def decide(**)
        Atlas::Router::DecisionResult.new(
          answers: {
            "task_role" => Atlas::Router::DecisionResult::ChoiceAnswer.new(
              choice: "developer", probabilities: {}, confidence: 0.8
            )
          },
          model: "m"
        )
      end
    end.new

    resolver = described_class.new(
      config: {
        "router" => {
          "default_model" => "fallback",
          "rules" => [{ "match" => { "task_role" => "developer" }, "model" => "dev-model" }],
          "classifier" => { "enabled" => true }
        }
      },
      classifier: Atlas::Router::JevLikeClassifier.new(engine: engine)
    )

    result = resolver.call(task: { objective: "write code" })
    expect(result.value!.model).to eq("dev-model")
  end
end
