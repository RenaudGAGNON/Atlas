# frozen_string_literal: true

module Atlas
  module Router
    # Uses a Jev-like DecisionEngine to decide whether to enter RunTurn.
    #
    # Default questions:
    # - addressed (noul) — is the user talking to Atlas?
    # - intent (choice) — question / command / chitchat / stop / other
    # - run_agent (noul) — should we spend a full agent turn?
    class TurnGate
      include Atlas::Types::ResultMixin

      Verdict = Data.define(:action, :decision, :reason) do
        def run? = action == :run_turn
        def skip? = action == :skip
        def stop? = action == :stop
      end

      DEFAULT_QUESTIONS = {
        "addressed" => DecisionQuestions::Noul.new(
          instructions: "Probability the message is addressed to the Atlas agent (not ambient chatter)."
        ),
        "intent" => DecisionQuestions::Choice.new(
          instructions: "Primary intent of the user message.",
          criteria: {
            "question" => "Asks for information or explanation",
            "command" => "Asks Atlas to do something / use tools",
            "chitchat" => "Greeting or small talk",
            "stop" => "Asks to stop / cancel / never mind",
            "other" => "Anything else"
          }
        ),
        "run_agent" => DecisionQuestions::Noul.new(
          instructions: "Probability a full agent RunTurn is warranted (tools/LLM), vs a short ack or ignore."
        )
      }.freeze

      def initialize(
        engine:,
        questions: DEFAULT_QUESTIONS,
        addressed_threshold: 0.45,
        run_threshold: 0.5,
        stop_confidence_min: 0.55,
        model: nil
      )
        @decide = Decide.new(engine: engine)
        @questions = questions
        @addressed_threshold = addressed_threshold.to_f
        @run_threshold = run_threshold.to_f
        @stop_confidence_min = stop_confidence_min.to_f
        @model = model
      end

      def call(user_message:, surface: nil, extra_state: {})
        state = {
          "user_message" => user_message.to_s,
          "surface" => surface.to_s
        }.merge(Hash(extra_state).transform_keys(&:to_s))

        result = @decide.call(state: state, questions: @questions, model: @model)
        return failure(result.failure) if result.failure?

        decision = result.value!
        success(verdict_for(decision))
      end

      private

      def verdict_for(decision)
        intent = decision.choice("intent").to_s
        addressed = decision.noul("addressed").to_f
        run_agent = decision.noul("run_agent").to_f

        if intent == "stop"
          conf = decision.confidence("intent").to_f
          if conf >= @stop_confidence_min
            return Verdict.new(action: :stop, decision: decision, reason: "intent=stop conf=#{conf}")
          end
          # Low-confidence stop from a decision model → treat as run_turn candidate
        end

        if addressed < @addressed_threshold
          return Verdict.new(
            action: :skip,
            decision: decision,
            reason: "addressed=#{addressed} < #{@addressed_threshold}"
          )
        end

        if run_agent < @run_threshold && intent == "chitchat"
          return Verdict.new(
            action: :skip,
            decision: decision,
            reason: "chitchat with run_agent=#{run_agent}"
          )
        end

        if run_agent < @run_threshold && intent == "other"
          return Verdict.new(
            action: :skip,
            decision: decision,
            reason: "other with run_agent=#{run_agent}"
          )
        end

        Verdict.new(action: :run_turn, decision: decision, reason: "intent=#{intent} run=#{run_agent}")
      end
    end
  end
end
