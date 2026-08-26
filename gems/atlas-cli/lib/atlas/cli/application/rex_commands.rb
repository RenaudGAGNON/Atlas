# frozen_string_literal: true

require "thor"
require "json"

module Atlas
  module CLI
    module Commands
      class Rex < Thor
        desc "weekly", "Weekly REX: digest → markdown report → optional GitHub PR"
        option :profile, aliases: "-p", type: :string
        option :days, type: :numeric, default: 7, desc: "Lookback window in days"
        option :dry_run, type: :boolean, default: false, desc: "Write report path logic without git/PR"
        option :no_pr, type: :boolean, default: false, desc: "Write report file only (commit/PR skipped)"
        option :no_llm, type: :boolean, default: false, desc: "Skip LLM polish (deterministic report)"
        def weekly
          profile = options[:profile] || Profile.name
          db = Database.connect(profile: profile)
          result = Atlas::Supervisor::RunWeeklyRex.new(db: db, repo_root: Dir.pwd).call(
            days: options[:days],
            dry_run: options[:dry_run],
            no_pr: options[:no_pr],
            no_llm: options[:no_llm]
          )
          abort(result.failure.message) if result.failure?

          payload = result.value!
          puts JSON.pretty_generate(
            week: payload[:report][:week_label],
            sessions: payload[:digest][:session_count],
            tokens: payload[:digest][:total_tokens_est],
            path: payload[:publish][:relative_path] || payload[:publish][:path],
            branch: payload[:publish][:branch],
            pr_url: payload[:publish][:pr_url],
            dry_run: payload[:publish][:dry_run],
            suggestions: payload[:report][:suggestions]
          )
        end
      end
    end
  end
end
