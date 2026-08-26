# frozen_string_literal: true

require "thor"
require "json"

module Atlas
  module CLI
    module Commands
      class Trace < Thor
        desc "session SESSION_ID", "Show span tree for a session"
        option :profile, aliases: "-p", type: :string
        option :json, type: :boolean, default: false, desc: "JSON output"
        option :kind, type: :string, desc: "Filter by span kind (turn, llm_round, tool_round, tool, session, …)"
        def session(session_id)
          profile = options[:profile] || Profile.name
          db = Database.connect(profile: profile)
          unless db.table_exists?(:runtime_events)
            abort("runtime_events table missing — run with DATABASE_URL or migrate")
          end

          store = Atlas::Runtime::SequelEventStore.new(db)
          result = Atlas::Runtime::TraceSession.new(event_store: store).call(
            session_id: session_id,
            kind: options[:kind]
          )
          abort(result.failure.message) if result.failure?

          payload = result.value!
          if options[:json]
            puts JSON.pretty_generate(payload)
            return
          end

          puts "session #{payload[:session_id]} (#{payload[:count]} events)"
          payload[:spans].each do |span|
            indent = span[:parent_span_id] ? "  " : ""
            puts "#{indent}#{format_span_line(span)}"
          end
        end

        no_commands do
          def format_span_line(span)
            parts = [span[:kind].to_s]
            parts << "role=#{span[:role]}" if span[:role]
            parts << "#{span[:duration_ms]}ms" if span[:duration_ms]
            count = span[:tool_call_count].to_i
            if count.positive? || span[:kind].to_s == "tool_round"
              parts << "tools=#{count}"
            end
            names = Array(span[:tool_names]).map(&:to_s).reject(&:empty?)
            names = [span[:tool_name].to_s] if names.empty? && span[:tool_name]
            parts << "names=#{names.join(',')}" if names.any?
            if span[:tool_successes] || span[:tool_failures]
              parts << "ok=#{span[:tool_successes].to_i}/fail=#{span[:tool_failures].to_i}"
            end
            parts.join(" ")
          end
        end
      end
    end
  end
end
