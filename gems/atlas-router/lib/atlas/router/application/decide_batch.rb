# frozen_string_literal: true

module Atlas
  module Router
    # Classify / score a batch of items via a DecisionEngine (System One or chat).
    #
    #   DecideBatch.new(engine:).call(
    #     items: [{ "id" => "1", "text" => "..." }],
    #     text_key: "text",
    #     questions: { keep: { type: "noul", instructions: "..." }, ... },
    #     filter: { "keep_if" => { "keep" => { "gte" => 0.6 } } }
    #   )
    class DecideBatch
      include Atlas::Types::ResultMixin

      DEFAULT_MAX_ITEMS = 50

      def initialize(engine:, max_items: DEFAULT_MAX_ITEMS)
        @decide = Decide.new(engine: engine)
        @max_items = max_items.to_i
      end

      def call(items:, questions:, text_key: "text", filter: nil, model: nil)
        list = Array(items).first(@max_items)
        raise Error, "items required" if list.empty?
        raise Error, "questions required" if questions.nil? || Hash(questions).empty?

        coerced_questions = DecisionQuestions.coerce(questions)
        annotated = list.map.with_index do |raw, index|
          item = normalize_item(raw, index)
          text = item[text_key.to_s].to_s
          text = item.values_at("title", "subject", "body", "content", "text").compact.join("\n") if text.empty?

          result = @decide.call(
            state: { "item" => item, "text" => text },
            questions: coerced_questions,
            model: model
          )
          raise result.failure if result.failure?

          decision = result.value!
          answers = (decision.to_h[:answers] || {}).transform_keys(&:to_s).transform_values do |payload|
            payload.is_a?(Hash) ? payload.transform_keys(&:to_s) : payload
          end
          item.merge(
            "answers" => answers,
            "decision_model" => decision.model
          )
        end

        kept, dropped = partition(annotated, filter)
        success(
          {
            "items" => annotated,
            "kept" => kept,
            "dropped" => dropped,
            "count" => annotated.size,
            "kept_count" => kept.size
          }
        )
      rescue StandardError => e
        failure(e)
      end

      private

      def normalize_item(raw, index)
        case raw
        when Hash
          raw.transform_keys(&:to_s).tap { |h| h["id"] ||= index.to_s }
        when String
          { "id" => index.to_s, "text" => raw }
        else
          { "id" => index.to_s, "text" => raw.to_s }
        end
      end

      def partition(items, filter)
        return [items, []] if filter.nil? || filter.empty?

        keep_if = (filter["keep_if"] || filter[:keep_if] || {}).transform_keys(&:to_s)
        return [items, []] if keep_if.empty?

        kept = []
        dropped = []
        items.each do |item|
          if matches_filter?(item, keep_if)
            kept << item
          else
            dropped << item
          end
        end
        [kept, dropped]
      end

      def matches_filter?(item, keep_if)
        answers = item["answers"] || {}
        keep_if.all? do |qid, rule|
          answer = answers[qid.to_s] || {}
          rule_h = rule.is_a?(Hash) ? rule.transform_keys(&:to_s) : {}
          if rule_h.key?("gte") || rule_h.key?("lte")
            value = (answer["noul"] || answer["score"] || answer["confidence"]).to_f
            ok = true
            ok &&= value >= rule_h["gte"].to_f if rule_h.key?("gte")
            ok &&= value <= rule_h["lte"].to_f if rule_h.key?("lte")
            ok
          elsif rule_h.key?("in")
            Array(rule_h["in"]).map(&:to_s).include?(answer["choice"].to_s)
          elsif rule_h.key?("eq")
            answer["choice"].to_s == rule_h["eq"].to_s ||
              answer["noul"].to_f == rule_h["eq"].to_f
          else
            true
          end
        end
      end
    end
  end
end
