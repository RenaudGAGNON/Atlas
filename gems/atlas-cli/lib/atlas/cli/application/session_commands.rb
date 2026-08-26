# frozen_string_literal: true

require "thor"
require "json"

module Atlas
  module CLI
    module Commands
      class Session < Thor
        desc "log SESSION_ID", "Show append-only session log (EPIC-45)"
        option :profile, aliases: "-p", type: :string
        option :source, type: :string, desc: "Filter by source (exact or prefix, e.g. tool: or skill:)"
        option :jsonl, type: :boolean, default: false, desc: "JSONL output"
        option :json, type: :boolean, default: false, desc: "Pretty JSON output"
        option :derive, type: :boolean, default: false, desc: "Project derive_messages only"
        def log(session_id)
          profile = options[:profile] || Profile.name
          db = Database.connect(profile: profile)
          unless db.table_exists?(:runtime_events)
            abort("runtime_events table missing — run with DATABASE_URL or migrate")
          end

          store = Atlas::Runtime::SequelEventStore.new(db)
          query = Atlas::Runtime::SessionLogQuery.new(event_store: store)

          if options[:derive]
            result = query.derive_messages(session_id: session_id)
            abort(result.failure.message) if result.failure?

            puts JSON.pretty_generate(result.value!)
            return
          end

          result = query.call(session_id: session_id, source: options[:source])
          abort(result.failure.message) if result.failure?

          payload = result.value!
          if options[:jsonl]
            payload[:records].each do |rec|
              puts JSON.generate(
                "session_id" => payload[:session_id],
                "seq" => rec[:seq],
                "time" => rec[:time],
                "source" => rec[:source],
                "turn_id" => rec[:turn_id],
                "payload" => rec[:payload]
              )
            end
            return
          end

          if options[:json]
            puts JSON.pretty_generate(payload)
            return
          end

          puts "session #{payload[:session_id]} (#{payload[:count]} log records)"
          payload[:records].each do |rec|
            summary = summarize_payload(rec[:payload])
            puts format(
              "  #%s %s %s %s",
              rec[:seq],
              rec[:source],
              rec[:time],
              summary
            )
          end
        end

        no_commands do
          def summarize_payload(payload)
            return "" unless payload.is_a?(Hash)

            if payload[:content] || payload["content"]
              text = (payload[:content] || payload["content"]).to_s.gsub(/\s+/, " ")
              return text[0, 80]
            end
            if payload[:phase] || payload["phase"]
              name = payload[:name] || payload["name"]
              phase = payload[:phase] || payload["phase"]
              return "#{phase} #{name}"
            end
            if payload[:prompt_tokens] || payload["prompt_tokens"]
              return "tokens=#{payload[:total_tokens] || payload['total_tokens']}"
            end

            keys = payload.keys.first(4).join(",")
            "{#{keys}}"
          end
        end
      end
    end
  end
end
