#!/usr/bin/env ruby
# frozen_string_literal: true

# Interactive benchmark TUI (Charm Ruby / Bubbletea).
#
#   bundle exec ruby benchmarks/agent_harness/tui.rb
#
# Configure model, seeds, tasks, waves — then press r to run.

require "bundler/setup"
require "bubbletea"

require_relative "lib/tui/app"

Bubbletea.run(
  AtlasAgentHarness::Tui::App.new,
  alt_screen: true,
  mouse_cell_motion: true
)
