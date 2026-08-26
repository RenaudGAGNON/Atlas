# frozen_string_literal: true

require "fileutils"
require "yaml"

module AtlasAgentHarness
  # Shared suite.yml loading + identical workdir prep for Atlas and Hermes.
  module SuiteTasks
    module_function

    ROOT = File.expand_path("..", __dir__)
    REPO = File.expand_path("../..", ROOT)
    SUITE_PATH = File.join(ROOT, "suite.yml")

    def suite
      @suite ||= YAML.load_file(SUITE_PATH)
    end

    def shared_tasks(ids: Coverage::LOCAL_TASKS)
      suite.fetch("tasks").select do |t|
        ids.include?(t["id"]) &&
          t["harness"] != "atlas_only" &&
          t["harness"] != "external" &&
          !%w[tau2 swebench].include?(t["source"].to_s)
      end
    end

    def atlas_only_tasks(ids: Coverage::ATLAS_ONLY_TASKS)
      suite.fetch("tasks").select do |t|
        ids.include?(t["id"]) && t["harness"] == "atlas_only"
      end
    end

    def atlas_tasks(ids: Coverage::WAVE_A_TASKS)
      shared_tasks(ids: ids) + atlas_only_tasks(ids: ids)
    end

    def workdir(run_id:, harness:, task_id:)
      File.join(REPO, "tmp/bench", run_id, harness.to_s, task_id)
    end

    def phases_for(task)
      Array(task["phases"]).empty? ? [task.merge("phase_id" => "main")] : task["phases"]
    end

    # Same inputs for both harnesses: empty out/, optional fixture tree, shared prompt.
    def prepare!(run_id:, harness:, task:, phase: nil, keep_workdir: false)
      dir = workdir(run_id: run_id, harness: harness, task_id: task["id"])
      FileUtils.rm_rf(dir) unless keep_workdir
      FileUtils.mkdir_p(File.join(dir, "out"))

      apply_setup!(dir, task)
      apply_setup!(dir, phase) if phase
      maybe_index_codegraph!(dir, task)

      prompt_src = phase || task
      prompt = build_prompt(workdir: dir, task: prompt_src, suite_task: task)
      File.write(File.join(dir, "PROMPT.md"), prompt)
      {
        workdir: dir,
        prompt: prompt,
        prompt_file: File.join(dir, "PROMPT.md"),
        phase_id: (phase && phase["id"]) || "main",
        expect: prompt_src["expect"] || task["expect"] || {}
      }
    end

    def between_phases!(workdir:, wipe: [])
      Array(wipe).each do |pattern|
        Dir.glob(File.join(workdir, pattern), File::FNM_DOTMATCH).each do |path|
          next if File.basename(path) == "." || File.basename(path) == ".."

          FileUtils.rm_rf(path)
        end
      end
      FileUtils.mkdir_p(File.join(workdir, "out"))
    end

    def apply_setup!(dir, spec)
      return unless spec.is_a?(Hash)

      case spec["setup"].to_s
      when "copy_fixture"
        src = File.join(ROOT, spec["fixture"].to_s)
        dest = File.join(dir, File.basename(src))
        FileUtils.cp(src, dest) if File.file?(src)
      when "copy_tree"
        src = File.join(ROOT, spec["tree"].to_s)
        if File.directory?(src)
          FileUtils.cp_r("#{src}/.", dir)
        end
      when "copy_skill"
        src = File.join(ROOT, spec["skill"].to_s)
        return unless File.directory?(src)

        name = File.basename(src)
        # Hermes / prompt path: ./skills/<name>
        dest = File.join(dir, "skills", name)
        FileUtils.mkdir_p(File.dirname(dest))
        FileUtils.rm_rf(dest)
        FileUtils.cp_r(src, dest)
        # Atlas SkillCatalog default: .atlas/skills/<name>
        atlas_dest = File.join(dir, ".atlas", "skills", name)
        FileUtils.mkdir_p(File.dirname(atlas_dest))
        FileUtils.rm_rf(atlas_dest)
        FileUtils.cp_r(src, atlas_dest)
      when "generate_corpus"
        generate_needle_corpus!(dir, spec)
      end
    end

    def generate_needle_corpus!(dir, spec)
      count = (spec["corpus_files"] || 40).to_i
      needle = spec["needle"].to_s
      index = (spec["needle_index"] || 27).to_i
      root = File.join(dir, "corpus")
      FileUtils.mkdir_p(root)
      count.times do |i|
        lines = Array.new(24) do |n|
          "event=#{i * 24 + n} status=ok host=node-#{(i % 9) + 1} msg=heartbeat"
        end
        lines << "SHIPMENT_PIN=#{needle}" if i == index
        File.write(File.join(root, format("log_%02d.txt", i)), "#{lines.join("\n")}\n")
      end
    end

    def maybe_index_codegraph!(dir, task)
      return unless task.is_a?(Hash) && task["codegraph"]

      begin
        require "atlas/plugin/codegraph"
        Atlas::Plugin::Codegraph::Indexer.new(root: dir).write!
      rescue LoadError => e
        warn "codegraph index skipped: #{e.message}"
      end
    end

    def build_prompt(workdir:, task:, suite_task: nil)
      expected = Array(task.dig("expect", "files"))
      expected_line =
        if expected.any?
          "Required deliverables (stop when all exist): #{expected.join(', ')}"
        else
          "Write deliverables under #{File.join(workdir, 'out')} unless the task says otherwise."
        end

      budget = task.dig("expect", "budget") || suite_task&.dig("expect", "budget") || {}
      budget_line =
        if budget["max_rounds"] || budget["max_tokens"]
          caps = []
          caps << "max_rounds=#{budget['max_rounds']}" if budget["max_rounds"]
          caps << "max_tokens≈#{budget['max_tokens']}" if budget["max_tokens"]
          "Efficiency budget (soft): #{caps.join(', ')}. Prefer precise tools over exhaustive reads."
        end

      <<~MSG
        Working directory: #{workdir}
        Stay inside this directory. Use relative paths only (never `cd` to a misspelled sibling).
        Prefer write_file / patch_file for deliverables — do not use shell heredocs (`cat <<EOF`) for required files.
        #{expected_line}
        #{budget_line}
        Prefer writing files directly. Avoid exploratory loops once deliverables exist. Do not modify files outside this directory.

        #{task['prompt']}
      MSG
    end
  end
end
