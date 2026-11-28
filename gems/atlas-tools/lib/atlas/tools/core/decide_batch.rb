# frozen_string_literal: true

module Atlas
  module Tools
    module Core
      module_function

      # Generic System One / decision-model batch classifier.
      # Domain (mail, tech watch, tickets…) comes from caller-supplied questions.
      def decide_batch
        Definition.build("decide.batch") do
          description <<~DESC.strip
            Classify or score a batch of items with a typed decision model (System One).
            Pass items plus Choice/Score/Noul questions. Optional filter keep_if returns kept/dropped.
            Use for any triage: inbox, tech watch, tickets — not domain-specific.
          DESC

          params do
            required(:items).array(:hash)
            required(:questions).hash
            optional(:text_key).maybe(:string)
            optional(:filter).maybe(:hash)
          end

          execute do |items:, questions:, text_key: "text", filter: nil, **_kwargs|
            require "atlas/router"

            batch = Atlas::Router::DecisionFactory.build_batch(config_root: Dir.pwd)
            raise Atlas::Tools::Error, "decision stack disabled (config/decision.yml)" if batch.nil?

            result = batch.call(
              items: items,
              questions: questions,
              text_key: text_key || "text",
              filter: filter
            )
            raise result.failure if result.failure?

            payload = result.value!
            Atlas::Response.text(
              "classified #{payload['count']} items (kept=#{payload['kept_count']})",
              details: payload
            )
          end
        end
      end
    end
  end
end
