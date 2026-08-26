# frozen_string_literal: true

require "fileutils"
require "open3"
require "time"

module Atlas
  module Supervisor
    # Writes REX report + opens a GitHub PR (or dry-run).
    class RexPrPublisher
      include Atlas::Types::ResultMixin

      def initialize(repo_root: Dir.pwd, runner: method(:system_capture))
        @repo_root = repo_root
        @runner = runner
      end

      def call(markdown:, week_label:, suggestions: [], dry_run: false, no_pr: false)
        rel_path = File.join("docs", "rex", "#{week_label}.md")
        abs_path = File.join(@repo_root, rel_path)
        FileUtils.mkdir_p(File.dirname(abs_path))
        File.write(abs_path, markdown)

        branch = "rex/weekly-#{week_label.downcase.tr(' ', '-')}"
        pr_body = build_pr_body(week_label, suggestions, rel_path)

        if dry_run || no_pr
          return success(
            path: abs_path,
            relative_path: rel_path,
            branch: branch,
            pr_url: nil,
            pr_body: pr_body,
            dry_run: true
          )
        end

        ensure_git!
        run!(%W[git checkout -B #{branch}])
        run!(%W[git add #{rel_path}])
        run!(["git", "commit", "-m", "docs(rex): weekly REX #{week_label}"])
        run!(%W[git push -u origin #{branch}])
        pr_url = create_pr(week_label, pr_body, branch)

        success(
          path: abs_path,
          relative_path: rel_path,
          branch: branch,
          pr_url: pr_url,
          pr_body: pr_body,
          dry_run: false
        )
      rescue StandardError => e
        failure(e)
      end

      private

      def build_pr_body(week_label, suggestions, rel_path)
        lines = [
          "## Summary",
          "Weekly REX Atlas **#{week_label}** — see `#{rel_path}`.",
          "",
          "## Suggestions",
          *Array(suggestions).map { |s| "- [ ] **#{s[:title] || s['title']}** (`#{s[:kind] || s['kind']}`) — #{s[:detail] || s['detail']}" },
          "",
          "## Test plan",
          "- [ ] Relire le rapport REX",
          "- [ ] Valider / adapter les knobs proposés (packing, org, souls)",
          "- [ ] Ne pas merger sans revue humaine"
        ]
        lines.join("\n")
      end

      def ensure_git!
        status, = @runner.call(%w[git rev-parse --is-inside-work-tree], chdir: @repo_root)
        raise Atlas::Types::ValidationError, "not a git repo: #{@repo_root}" unless status.success?
      end

      def create_pr(week_label, body, branch)
        title = "REX weekly #{week_label}"
        status, out = @runner.call(
          ["gh", "pr", "create", "--title", title, "--body", body, "--head", branch],
          chdir: @repo_root
        )
        return out.strip if status.success?

        warn "[rex] gh pr create failed: #{out}"
        nil
      end

      def run!(argv)
        status, out = @runner.call(argv, chdir: @repo_root)
        raise Atlas::Types::ValidationError, "command failed: #{argv.join(' ')}\n#{out}" unless status.success?

        out
      end

      def system_capture(argv, chdir:)
        out, status = Open3.capture2e(*argv, chdir: chdir)
        [status, out]
      end
    end
  end
end
