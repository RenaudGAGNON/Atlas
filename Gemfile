# frozen_string_literal: true

source "https://rubygems.org"

ruby file: ".ruby-version"

gemspec

gem "atlas-admin", path: "gems/atlas-admin"
gem "atlas-cli", path: "gems/atlas-cli"
gem "atlas-context", path: "gems/atlas-context"
gem "atlas-eval", path: "gems/atlas-eval"
gem "atlas-gateway", path: "gems/atlas-gateway"
gem "atlas-events", path: "gems/atlas-events"
gem "atlas-mcp", path: "gems/atlas-mcp"
gem "atlas-memory", path: "gems/atlas-memory"
gem "atlas-mission", path: "gems/atlas-mission"
gem "atlas-plugin-caveman", path: "gems/atlas-plugin-caveman"
gem "atlas-plugin-codegraph", path: "gems/atlas-plugin-codegraph"
gem "atlas-plugin-hermes-fc", path: "gems/atlas-plugin-hermes-fc"
gem "atlas-plugins", path: "gems/atlas-plugins"
gem "atlas-ports", path: "gems/atlas-ports"
gem "atlas-response", path: "gems/atlas-response"
gem "atlas-router", path: "gems/atlas-router"
gem "atlas-runtime", path: "gems/atlas-runtime"
gem "atlas-supervisor", path: "gems/atlas-supervisor"
gem "atlas-swarm", path: "gems/atlas-swarm"
gem "atlas-team", path: "gems/atlas-team"
gem "atlas-tools", path: "gems/atlas-tools"
gem "atlas-types", path: "gems/atlas-types"
gem "atlas-validator", path: "gems/atlas-validator"
gem "atlas-workflow", path: "gems/atlas-workflow"

gem "redis", "~> 5.4"
gem "puma", "~> 6.5"
gem "pg", "~> 1.5"

group :development, :test do
  gem "rake", "~> 13.2"
  gem "rbs", "~> 3.8"
  gem "rspec", "~> 3.13"
  gem "rubocop", "~> 1.75"
  gem "rubocop-rspec", "~> 3.5"
  gem "sequel", "~> 5.88"
  gem "sqlite3", "~> 2.5"
end

# Local ONNX STT (ankane/onnxruntime-ruby) — pulled via atlas-gateway
gem "onnxruntime", ">= 0.9"

gem "bubbletea", "~> 0.1.4", group: :development
gem "lipgloss", "~> 0.2.2", group: :development
gem "bubbles", "~> 0.1.1", group: :development
