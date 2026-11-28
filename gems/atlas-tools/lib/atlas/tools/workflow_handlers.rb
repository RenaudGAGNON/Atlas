# frozen_string_literal: true

require "fileutils"
require "tmpdir"

module Atlas
  module Tools
    module WorkflowHandlers
      module_function

      def register_all(registry)
        register_fs_handlers(registry)
        register_git_handlers(registry)
        register_codegraph_handlers(registry)
        Gmail.register(registry)
        Marketing.register(registry)
        Observability.register(registry)
        Rex.register(registry)
        PackBridge.register(registry)
        Decide.register(registry)
        registry
      end

      def register_fs_handlers(registry)
        registry.register("fs.create_temp_workdir") do |ctx|
          dir = Dir.mktmpdir("atlas-workflow-")
          ctx.workflow_run.write_blackboard(section: "fs", key: "workdir", value: dir)
          { path: dir }
        end

        registry.register("fs.remove_workdir") do |ctx|
          dir = workdir_path(ctx)
          FileUtils.rm_rf(dir) if dir && File.directory?(dir)
          { removed: dir }
        end
      end

      def register_git_handlers(registry)
        registry.register("git.clone") do |ctx|
          workdir = workdir_path(ctx)
          repo_url = ctx.workflow_run.inputs.fetch("repo_url")
          source = repo_url.start_with?("/") ? "file://#{repo_url}" : repo_url
          target = File.join(workdir, "repo")
          run_git(["clone", source, target])
          ctx.workflow_run.write_blackboard(section: "git", key: "repo_path", value: target)
          { cloned: target, repo_url: repo_url }
        end

        registry.register("git.create_branch") do |ctx|
          repo = repo_path(ctx)
          prefix = ctx.workflow_run.inputs.fetch("branch_prefix", "atlas/")
          branch = "#{prefix}#{ctx.workflow_run.inputs.fetch('issue_id', 'issue')}"
          run_git(["checkout", "-b", branch], chdir: repo)
          { branch: branch, repo_path: repo }
        end

        registry.register("git.push_commits") do |ctx|
          repo = repo_path(ctx)
          log = run_git(%w[log --oneline -5], chdir: repo)
          { pushed: true, recent_commits: log.lines.map(&:strip) }
        end
      end

      def register_codegraph_handlers(registry)
        registry.register("codegraph.index") { |ctx| index_codegraph(ctx) }
        registry.register("codegraph.query") { |ctx| query_codegraph(ctx) }
      end

      def index_codegraph(ctx)
        root = codegraph_root(ctx)
        dest = File.join(root, ".atlas", "codegraph.json")
        graph = codegraph_indexer.new(root: root).write!(dest)
        ctx.workflow_run.write_blackboard(section: "codegraph", key: "path", value: dest)
        {
          indexed: true,
          path: dest,
          nodes: Array(graph[:nodes] || graph["nodes"]).size,
          edges: Array(graph[:edges] || graph["edges"]).size
        }
      end

      def query_codegraph(ctx)
        path = ctx.workflow_run.blackboard.dig("codegraph", "path")
        name = ctx.inputs["name"] || ctx.workflow_run.inputs["name"] || ctx.workflow_run.inputs["symbol"]
        codegraph_query.new(path: path).call(name: name.to_s)
      end

      def codegraph_root(ctx)
        repo_path(ctx)
      rescue Atlas::Types::ValidationError
        workdir_path(ctx)
      end

      def codegraph_indexer
        require_codegraph!
        Atlas::Plugin::Codegraph::Indexer
      end

      def codegraph_query
        require_codegraph!
        Atlas::Plugin::Codegraph::Query
      end

      def require_codegraph!
        return if defined?(Atlas::Plugin::Codegraph::Indexer)

        require "atlas/plugin/codegraph"
      end

      def workdir_path(ctx)
        run = ctx.workflow_run
        from_board = run.blackboard.dig("fs", "workdir")
        return from_board if from_board

        output = run.step_run("workdir")&.output
        path = output.is_a?(Hash) ? (output[:path] || output["path"]) : nil
        raise Atlas::Types::ValidationError, "workdir not initialized" unless path

        path
      end

      def repo_path(ctx)
        run = ctx.workflow_run
        from_board = run.blackboard.dig("git", "repo_path")
        return from_board if from_board

        output = run.step_run("clone")&.output
        cloned = output.is_a?(Hash) ? (output[:cloned] || output["cloned"]) : nil
        raise Atlas::Types::ValidationError, "repository not cloned" unless cloned

        cloned
      end

      def run_git(args, chdir: nil)
        cmd = ["git", *args]
        raise "invalid git args: #{cmd.inspect}" if cmd.any?(&:nil?)

        out, status = if chdir
                        Open3.capture2e(*cmd, chdir: chdir)
                      else
                        Open3.capture2e(*cmd)
                      end
        raise "git #{args.join(' ')} failed: #{out}" unless status.success?

        out
      end
    end
  end
end

require "open3"
require_relative "adapters/mailbox"
require_relative "workflow_handlers/gmail"
require_relative "workflow_handlers/marketing"
require_relative "workflow_handlers/observability"
require_relative "workflow_handlers/rex"
require_relative "workflow_handlers/pack_bridge"
require_relative "workflow_handlers/decide"
