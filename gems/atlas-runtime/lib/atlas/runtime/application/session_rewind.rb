# frozen_string_literal: true

module Atlas
  module Runtime
    class SessionRewind
      include Atlas::Types::ResultMixin

      def initialize(event_store:)
        @query = SessionLogQuery.new(event_store: event_store)
      end

      def call(session_id:, to_event_id:, dry_run: true)
        result = @query.call(session_id: session_id)
        return result if result.failure?

        records = result.value![:records]
        idx = records.index { |r| r[:id].to_s == to_event_id.to_s || r[:seq].to_s == to_event_id.to_s }
        return failure(Atlas::Types::ValidationError.new("event not found: #{to_event_id}")) unless idx

        sliced = records[0..idx]
        messages = derive_from(sliced)
        success(
          session_id: session_id.to_s,
          to_event_id: to_event_id.to_s,
          dry_run: dry_run,
          record_count: sliced.size,
          messages: messages
        )
      end

      private

      def derive_from(records)
        messages = []
        records.each do |rec|
          case rec[:source].to_s
          when "system_prompt"
            content = rec.dig(:payload, :content) || rec.dig(:payload, "content")
            messages << { role: "system", content: content.to_s } if content
          when "user"
            content = rec.dig(:payload, :content) || rec.dig(:payload, "content")
            messages << { role: "user", content: content.to_s } if content
          when "assistant", /\Aassistant/
            content = rec.dig(:payload, :content) || rec.dig(:payload, "content")
            messages << { role: "assistant", content: content.to_s } if content
          end
        end
        messages
      end
    end
  end
end
