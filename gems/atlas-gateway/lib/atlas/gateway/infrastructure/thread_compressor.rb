# frozen_string_literal: true

module Atlas
  module Gateway
    # Heuristic compress of a chat thread into a durable artifact + summary.
    class ThreadCompressor
      include Atlas::Types::ResultMixin

      KEEP_LAST = 4

      def initialize(store:, memory_store: nil)
        @store = store
        @memory_store = memory_store
      end

      def call(thread_id:, keep_last: KEEP_LAST, retain_memory: true)
        thread = @store.get_thread(thread_id)
        return failure(Atlas::Types::NotFoundError.new("thread #{thread_id}")) unless thread

        messages = @store.list_messages(thread_id)
        return failure(Atlas::Types::ValidationError.new("no messages")) if messages.empty?

        older = messages.length > keep_last ? messages[0...-keep_last] : messages
        summary = build_summary(older)
        artifact = @store.attach_artifact!(
          thread_id: thread_id,
          kind: "compress_summary",
          payload: { summary: summary, compressed_count: older.length },
          anchor_message_id: messages[-keep_last]&.dig(:id) || messages.last[:id]
        )
        @store.trim_messages_before!(thread_id: thread_id, keep_last: keep_last) if messages.length > keep_last

        if retain_memory && @memory_store
          @memory_store.retain(
            content: summary,
            scope: "conversation:#{thread_id}",
            cognitive_type: "world",
            metadata: { kind: "thread_summary" }
          )
        end

        success(thread_id: thread_id, artifact_id: artifact[:id], summary: summary)
      end

      private

      def build_summary(messages)
        lines = messages.map do |m|
          body = m[:content].to_s.gsub(/\s+/, " ").strip
          body = "#{body[0, 240]}…" if body.length > 240
          "#{m[:role]}: #{body}"
        end
        "Compressed #{messages.length} messages:\n#{lines.join("\n")}"
      end
    end
  end
end
