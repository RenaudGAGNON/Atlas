# frozen_string_literal: true

require "thread"

require "bubbletea"
require "bubbles"
require "lipgloss"

require_relative "config"
require_relative "task_catalog"
require_relative "executor"
require_relative "settings_store"
require_relative "../coverage"

module AtlasAgentHarness
  module Tui
    class LogPollMessage < Bubbletea::Message; end

    class RunFinishedMessage < Bubbletea::Message
      attr_reader :exit_code

      def initialize(exit_code)
        super()
        @exit_code = exit_code
      end
    end

    # Interactive benchmark launcher (Charm Ruby / Bubbletea).
    class App
      include Bubbletea::Model

      SCREEN_SETUP = :setup
      SCREEN_TASKS = :tasks
      SCREEN_RUN = :run

      FIELD_MODE = 0
      FIELD_MODEL = 1
      FIELD_RUN_ID = 2
      FIELD_SEEDS = 3
      FIELD_JUDGE = 4
      FIELD_COMPARE = 5
      FIELD_ATLAS = 6
      FIELD_HERMES = 7
      FIELD_SUITE = 8
      FIELD_FIXTURE = 9
      FIELD_WAVES = 10
      FIELD_TAU2_ROOT = 11

      def initialize
        @screen = SCREEN_SETUP
        @config = RunConfig.defaults
        SettingsStore.apply_env!(@config.tau2_root)
        @tasks = TaskCatalog.load
        @config = @config.with(enabled_task_ids: TaskCatalog.enabled_ids(@tasks))

        @width = 80
        @height = 24
        @field_idx = 0
        @running = false
        @exit_code = 0
        @log_queue = Queue.new
        @log_lines = []
        @status = ""

        @model_input = Bubbles::TextInput.new
        @model_input.prompt = "model: "
        @model_input.placeholder = "openai/gpt-4o"
        @model_input.value = @config.model

        @run_id_input = Bubbles::TextInput.new
        @run_id_input.prompt = "run_id: "
        @run_id_input.value = @config.run_id

        @tau2_root_input = Bubbles::TextInput.new
        @tau2_root_input.prompt = "tau2: "
        @tau2_root_input.placeholder = "~/src/tau2-bench"
        @tau2_root_input.value = @config.tau2_root

        @styles = build_styles
        @task_list = build_task_list
        @spinner = Bubbles::Spinner.new
        @spinner.spinner = Bubbles::Spinners::DOT

        @viewport = Bubbles::Viewport.new(width: 80, height: 10)

        @coverage = Coverage.probe(tau2_root: @config.tau2_root)
      end

      def init
        @spinner, cmd = @spinner.init if @spinner.respond_to?(:init)
        [self, Bubbletea.batch(schedule_log_poll, @spinner&.tick)]
      end

      def update(message)
        case message
        when LogPollMessage
          drain_log_queue
          return [self, schedule_log_poll]

        when RunFinishedMessage
          @running = false
          @exit_code = message.exit_code
          @status = message.exit_code.zero? ? "Run completed" : "Run failed (exit #{message.exit_code})"
          return [self, nil]

        when Bubbles::Spinner::TickMessage
          if @running
            @spinner, cmd = @spinner.update(message)
            return [self, cmd]
          end
          return [self, nil]
        end

        if @running && @screen == SCREEN_RUN
          @viewport, cmd = @viewport.update(message)
          return [self, cmd]
        end

        case message
        when Bubbletea::WindowSizeMessage
          @width = message.width
          @height = message.height
          resize_components
          return [self, nil]

        when Bubbletea::KeyMessage
          return handle_key(message)
        end

        if editing_field?
          input = focused_input
          if input
            input, cmd = input.update(message)
            assign_input(input)
            sync_config_from_inputs
            return [self, cmd]
          end
        end

        if @screen == SCREEN_TASKS
          @task_list, cmd = @task_list.update(message)
          return [self, cmd]
        end

        [self, nil]
      end

      def view
        lines = []
        lines << header
        lines << ""

        case @screen
        when SCREEN_SETUP
          lines << setup_panel
        when SCREEN_TASKS
          lines << tasks_panel
        when SCREEN_RUN
          lines << run_panel
        end

        lines << ""
        lines << footer
        @styles[:root].render(lines.join("\n"))
      end

      private

      def build_styles
        {
          root: Lipgloss::Style.new,
          title: Lipgloss::Style.new.bold(true).foreground("#7D56F4"),
          subtitle: Lipgloss::Style.new.foreground("#626262"),
          label: Lipgloss::Style.new.foreground("#04B575"),
          value: Lipgloss::Style.new.foreground("#FFFDF5"),
          dim: Lipgloss::Style.new.foreground("#626262"),
          warn: Lipgloss::Style.new.foreground("#FF6B6B"),
          ok: Lipgloss::Style.new.foreground("#04B575"),
          border: Lipgloss::Style.new.border(:rounded).border_foreground("#7D56F4").padding(0, 1),
          selected: Lipgloss::Style.new.bold(true).foreground("#FF6B6B"),
          help: Lipgloss::Style.new.foreground("#626262")
        }
      end

      def build_task_list
        list = Bubbles::List.new(task_list_items, width: [@width - 4, 40].max, height: list_height)
        list.title = "Tasks"
        list.show_filter = true
        list.show_pagination = true
        list.selected_item_style = @styles[:selected]
        list
      end

      def task_list_items
        @tasks
      end

      def resize_components
        w = [@width - 4, 40].max
        h = list_height
        @task_list.width = w
        @task_list.height = h
        @task_list.items = task_list_items
        @viewport.width = w
        @viewport.height = [(@height / 2).floor, 8].max
      end

      def list_height
        [(@height * 0.55).floor, 10].max
      end

      def header
        enabled = @tasks.count(&:enabled)
        cov = Coverage.summarize(@coverage)
        title = @styles[:title].render("Atlas Benchmark")
        meta = @styles[:subtitle].render(
          "  #{enabled}/#{@tasks.length} tasks  ·  LLM=#{llm_status}  ·  hermes=#{yes_no(@coverage[:hermes_cli])}"
        )
        "#{title}#{meta}\n#{@styles[:dim].render(cov)}"
      end

      def llm_status
        @config.llm_ready? ? @styles[:ok].render("ready") : @styles[:warn].render("missing key")
      end

      def yes_no(v)
        v ? "yes" : "no"
      end

      def setup_panel
        rows = []
        rows << screen_tabs
        rows << ""
        rows << field_line(FIELD_MODE, "Mode", mode_label(@config.mode))
        rows << field_line(FIELD_MODEL, "Model", editing_field?(FIELD_MODEL) ? @model_input.view : @config.model)
        rows << field_line(FIELD_RUN_ID, "Run ID", editing_field?(FIELD_RUN_ID) ? @run_id_input.view : @config.run_id)
        rows << field_line(FIELD_SEEDS, "Seeds", @config.seeds.to_s)
        rows << field_line(FIELD_JUDGE, "LLM judge", toggle_label(@config.judge))
        rows << field_line(FIELD_COMPARE, "Compare after", toggle_label(@config.compare))
        rows << field_line(
          FIELD_TAU2_ROOT,
          "TAU2_ROOT",
          editing_field?(FIELD_TAU2_ROOT) ? @tau2_root_input.view : tau2_root_label
        )

        if %w[local_both protocol].include?(@config.mode)
          rows << field_line(FIELD_ATLAS, "Run Atlas", toggle_label(@config.run_atlas))
          rows << field_line(FIELD_HERMES, "Run Hermes", toggle_label(@config.run_hermes))
        end

        if @config.mode == "protocol"
          rows << field_line(FIELD_WAVES, "Waves", @config.waves.join(", "))
        end

        if @config.mode == "unified"
          rows << field_line(FIELD_SUITE, "Suite", @config.suite)
          rows << field_line(FIELD_FIXTURE, "Fixture import", toggle_label(@config.fixture))
          if @config.suite == "tau2"
            rows << @styles[:dim].render(
              "  τ² domain=#{@config.tau2_domain} tasks=#{@config.tau2_num_tasks} exec=#{toggle_label(@config.tau2_exec)}"
            )
          elsif @config.suite == "swebench"
            rows << @styles[:dim].render(
              "  SWE dataset=#{@config.swebench_dataset} eval=#{toggle_label(@config.swebench_eval)}"
            )
          end
        end

        @styles[:border].render(rows.join("\n"))
      end

      def tasks_panel
        enabled = @tasks.count(&:enabled)
        header = @styles[:label].render("Enabled: #{enabled}/#{@tasks.length}")
        "#{screen_tabs}\n\n#{header}\n\n#{@task_list.view}"
      end

      def run_panel
        spin = @running ? "#{@spinner.view} Running…" : (@exit_code.zero? ? "✓ Done" : "✗ Failed")
        lines = [
          screen_tabs,
          "",
          @styles[:label].render(spin),
          @status,
          "",
          @viewport.view
        ]
        @styles[:border].render(lines.join("\n"))
      end

      def screen_tabs
        tabs = {
          SCREEN_SETUP => "1 Config",
          SCREEN_TASKS => "2 Tasks",
          SCREEN_RUN => "3 Run"
        }
        tabs.map do |key, label|
          key == @screen ? @styles[:selected].render("[#{label}]") : @styles[:dim].render(" #{label} ")
        end.join("")
      end

      def field_line(field, label, value)
        prefix =
          if current_field == field && @screen == SCREEN_SETUP
            @styles[:selected].render("▸ ")
          else
            "  "
          end
        "#{prefix}#{@styles[:label].render("#{label.ljust(14)}")} #{@styles[:value].render(value)}"
      end

      def current_field
        visible_fields[@field_idx] || FIELD_MODE
      end

      def mode_label(mode)
        {
          "local_atlas" => "Local · Atlas only",
          "local_hermes" => "Local · Hermes only",
          "local_both" => "Local · Atlas + Hermes",
          "protocol" => "Protocol · Atlas vs Hermes (waves)",
          "unified" => "Unified · run.rb (τ² / SWE)"
        }[mode] || mode
      end

      def tau2_root_label
        root = @config.tau2_root.to_s
        return @styles[:dim].render("(not set)") if root.empty?

        ok = @coverage[:tau2_root] || @coverage[:tau2_cli]
        tag = ok ? @styles[:ok].render(" ✓") : @styles[:warn].render(" ?")
        root + tag
      end

      def toggle_label(on)
        on ? @styles[:ok].render("ON") : @styles[:dim].render("OFF")
      end

      def footer
        if @running
          return @styles[:help].render("Running… logs stream below · q abort UI (process continues in thread)")
        end

        case @screen
        when SCREEN_SETUP
          @styles[:help].render(
            "Tab field · Enter edit/save TAU2_ROOT · ←→ mode · +/- seeds · Space toggle · r run · q quit"
          )
        when SCREEN_TASKS
          @styles[:help].render(
            "↑↓ navigate · Space toggle task · a all · n none · b baseline · d deep · w wave-A · / filter · 1/2/3 · r run · q quit"
          )
        else
          @styles[:help].render("1/2/3 screens · r new run · q quit")
        end
      end

      def handle_key(message)
        key = message.to_s

        if key == "q" || key == "ctrl+c"
          return [self, Bubbletea.quit]
        end

        if key == "r" && !@running
          return start_run
        end

        case key
        when "1" then @screen = SCREEN_SETUP
        when "2" then @screen = SCREEN_TASKS
        when "3" then @screen = SCREEN_RUN if @running || @log_lines.any?
        end

        return [self, nil] if @running

        case @screen
        when SCREEN_SETUP
          handle_setup_key(key, message)
        when SCREEN_TASKS
          handle_tasks_key(key, message)
        else
          [self, nil]
        end
      end

      def handle_setup_key(key, message)
        case key
        when "tab"
          @field_idx = (@field_idx + 1) % visible_fields.length
          blur_inputs
        when "shift+tab", "backtab"
          @field_idx = (@field_idx - 1) % visible_fields.length
          blur_inputs
        when "enter"
          if editing_field?
            save_tau2_root! if current_field == FIELD_TAU2_ROOT
            sync_config_from_inputs
            blur_inputs
            refresh_tau2_coverage!
          else
            focus_field_input
          end
        when "left", "right"
          cycle_field_value(key == "right")
        when "+", "="
          bump_seeds(1) if current_field == FIELD_SEEDS
        when "-", "_"
          bump_seeds(-1) if current_field == FIELD_SEEDS
        when " "
          toggle_boolean_field
        when "up", "k"
          @field_idx = (@field_idx - 1) % visible_fields.length
          blur_inputs
        when "down", "j"
          @field_idx = (@field_idx + 1) % visible_fields.length
          blur_inputs
        else
          if editing_field?
            input = focused_input
            return [self, nil] unless input

            input, cmd = input.update(message)
            assign_input(input)
            sync_config_from_inputs
            return [self, cmd]
          end
        end

        [self, nil]
      end

      def handle_tasks_key(key, _message)
        case key
        when " "
          toggle_selected_task
        when "a"
          @tasks = TaskCatalog.enable_all!(@tasks)
        when "n"
          @tasks = TaskCatalog.disable_all!(@tasks)
        when "b"
          @tasks = TaskCatalog.disable_all!(@tasks)
          @tasks = TaskCatalog.enable_ids!(@tasks, Coverage::LOCAL_TASKS)
        when "d"
          @tasks = TaskCatalog.disable_all!(@tasks)
          @tasks = TaskCatalog.enable_ids!(@tasks, Coverage::DEEP_TASKS)
        when "w"
          @tasks = TaskCatalog.disable_all!(@tasks)
          @tasks = TaskCatalog.enable_ids!(@tasks, Coverage::WAVE_A_TASKS)
        end
        @config = @config.with(enabled_task_ids: TaskCatalog.enabled_ids(@tasks))
        @task_list.items = task_list_items
        [self, nil]
      end

      def visible_fields
        fields = [FIELD_MODE, FIELD_MODEL, FIELD_RUN_ID, FIELD_SEEDS, FIELD_JUDGE, FIELD_COMPARE, FIELD_TAU2_ROOT]
        fields += [FIELD_ATLAS, FIELD_HERMES] if %w[local_both protocol].include?(@config.mode)
        fields << FIELD_WAVES if @config.mode == "protocol"
        fields += [FIELD_SUITE, FIELD_FIXTURE] if @config.mode == "unified"
        fields
      end

      def cycle_field_value(forward)
        case current_field
        when FIELD_MODE
          @config = forward ? @config.cycle_mode! : cycle_mode_back
          @field_idx = @field_idx.clamp(0, visible_fields.length - 1)
        when FIELD_SUITE
          @config = forward ? @config.cycle_suite! : cycle_suite_back
        when FIELD_WAVES
          @config = forward ? cycle_waves : cycle_waves_back
        when FIELD_SEEDS
          bump_seeds(forward ? 1 : -1)
        end
        sync_inputs_from_config
      end

      def cycle_mode_back
        idx = RunConfig::MODES.index(@config.mode) || 0
        @config.with(mode: RunConfig::MODES[(idx - 1) % RunConfig::MODES.length])
      end

      def cycle_suite_back
        idx = RunConfig::SUITES.index(@config.suite) || 0
        @config.with(suite: RunConfig::SUITES[(idx - 1) % RunConfig::SUITES.length])
      end

      def cycle_waves
        presets = [
          %w[A B C],
          %w[A],
          %w[A B],
          %w[check A B C],
          []
        ]
        idx = presets.index(@config.waves) || -1
        @config.with(waves: presets[(idx + 1) % presets.length])
      end

      def cycle_waves_back
        presets = [
          %w[A B C],
          %w[A],
          %w[A B],
          %w[check A B C],
          []
        ]
        idx = presets.index(@config.waves) || 0
        @config.with(waves: presets[(idx - 1) % presets.length])
      end

      def toggle_boolean_field
        case current_field
        when FIELD_JUDGE
          @config = @config.with(judge: !@config.judge)
        when FIELD_COMPARE
          @config = @config.with(compare: !@config.compare)
        when FIELD_ATLAS
          @config = @config.with(run_atlas: !@config.run_atlas)
        when FIELD_HERMES
          @config = @config.with(run_hermes: !@config.run_hermes)
        when FIELD_FIXTURE
          @config = @config.with(fixture: !@config.fixture)
        end
      end

      def bump_seeds(delta)
        seeds = (@config.seeds + delta).clamp(1, 10)
        @config = @config.with(seeds: seeds)
      end

      def editing_field?(field = nil)
        if field
          current_field == field && input_for_field(field)&.focused?
        else
          focused_input
        end
      end

      def input_for_field(field)
        case field
        when FIELD_MODEL then @model_input
        when FIELD_RUN_ID then @run_id_input
        when FIELD_TAU2_ROOT then @tau2_root_input
        end
      end

      def focused_input
        input = input_for_field(current_field)
        input&.focused? ? input : nil
      end

      def focus_field_input
        blur_inputs
        case current_field
        when FIELD_MODEL
          @model_input.focus
        when FIELD_RUN_ID
          @run_id_input.focus
        when FIELD_TAU2_ROOT
          @tau2_root_input.focus
        end
      end

      def blur_inputs
        @model_input.blur
        @run_id_input.blur
        @tau2_root_input.blur
      end

      def assign_input(input)
        case current_field
        when FIELD_MODEL then @model_input = input
        when FIELD_RUN_ID then @run_id_input = input
        when FIELD_TAU2_ROOT then @tau2_root_input = input
        end
      end

      def sync_config_from_inputs
        @config = @config.with(
          model: @model_input.value.strip.empty? ? @config.model : @model_input.value.strip,
          run_id: @run_id_input.value.strip.empty? ? @config.run_id : @run_id_input.value.strip,
          tau2_root: @tau2_root_input.value.strip
        )
      end

      def sync_inputs_from_config
        @model_input.value = @config.model
        @run_id_input.value = @config.run_id
        @tau2_root_input.value = @config.tau2_root
      end

      def save_tau2_root!
        sync_config_from_inputs
        saved = SettingsStore.save!(tau2_root: @config.tau2_root)
        @config = @config.with(tau2_root: saved)
        @tau2_root_input.value = saved
        @status = saved.empty? ? "TAU2_ROOT cleared" : "Saved TAU2_ROOT → bench.local.yml + .env"
      end

      def refresh_tau2_coverage!
        @coverage = Coverage.probe(tau2_root: @config.tau2_root)
      end

      def toggle_selected_task
        selected = @task_list.selected_item
        return unless selected.is_a?(TaskCatalog::Task)

        idx = @tasks.index { |t| t.id == selected.id }
        return unless idx

        @tasks[idx] = @tasks[idx].with(enabled: !@tasks[idx].enabled)
        @config = @config.with(enabled_task_ids: TaskCatalog.enabled_ids(@tasks))
        @task_list.items = task_list_items
      end

      def start_run
        sync_config_from_inputs
        saved = SettingsStore.load[:tau2_root]
        save_tau2_root! if @config.tau2_root.to_s.strip != saved.to_s.strip
        SettingsStore.apply_env!(@config.tau2_root)
        refresh_tau2_coverage!
        blur_inputs
        @config = @config.with(enabled_task_ids: TaskCatalog.enabled_ids(@tasks))

        unless @config.llm_ready?
          @status = "Missing OPENROUTER_API_KEY / OPENAI_API_KEY"
          @screen = SCREEN_RUN
          return [self, nil]
        end

        if @config.enabled_task_ids.empty? && @config.mode != "unified"
          @status = "No tasks enabled"
          @screen = SCREEN_RUN
          return [self, nil]
        end

        @running = true
        @screen = SCREEN_RUN
        @log_lines = []
        @viewport.content = ""
        @status = "Starting #{@config.mode}…"
        @exit_code = 0

        cfg = @config
        queue = @log_queue

        run_proc = lambda {
          executor = Executor.new(log: ->(line) { queue << line })
          code = executor.call(cfg)
          RunFinishedMessage.new(code)
        }

        spinner_cmd = @spinner.tick if @spinner.respond_to?(:tick)
        [self, Bubbletea.batch(run_proc, spinner_cmd, schedule_log_poll)]
      end

      def schedule_log_poll
        Bubbletea.tick(0.15) { LogPollMessage.new }
      end

      def drain_log_queue
        loop do
          line = @log_queue.pop(true)
          @log_lines << line
          @log_lines.shift if @log_lines.length > 500
          @viewport.content = @log_lines.join("\n")
          @viewport.goto_bottom
        end
      rescue ThreadError
        nil
      end
    end
  end
end
