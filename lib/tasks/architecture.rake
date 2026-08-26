# frozen_string_literal: true

namespace :architecture do
  desc "Verify gem dependency boundaries (domain gems must not import cli/gateway)"
  task :check do
    violations = ArchitectureChecker.new.call
    if violations.empty?
      puts "Architecture boundaries OK"
    else
      violations.each { |v| warn "BOUNDARY VIOLATION: #{v}" }
      abort "Architecture boundary check failed (#{violations.size} violation(s))"
    end
  end
end

# Scans gem sources for forbidden require/load patterns.
class ArchitectureChecker
  SURFACES = [/atlas-cli/, /atlas-gateway/, /atlas-admin/].freeze
  SWARM = [%r{atlas[-/]swarm}].freeze
  DOMAIN = (SURFACES + SWARM).freeze

  RULES = {
    "atlas-types" => {
      forbidden: [%r{atlas[-/]}],
      allowed_gems: []
    },
    "atlas-ports" => {
      forbidden: DOMAIN + [/atlas-runtime/, /atlas-mission/],
      allowed_gems: ["atlas-types"]
    },
    "atlas-events" => {
      forbidden: DOMAIN + [%r{infrastructure/}],
      allowed_gems: ["atlas-types"]
    },
    "atlas-memory" => {
      forbidden: DOMAIN + [/atlas-runtime/, /atlas-mission/, /atlas-workflow/, /atlas-tools/],
      allowed_gems: %w[atlas-types atlas-ports]
    },
    "atlas-context" => {
      forbidden: DOMAIN + [/atlas-runtime/, /atlas-mission/, /atlas-workflow/, /atlas-tools/],
      allowed_gems: %w[atlas-types]
    },
    "atlas-workflow" => {
      forbidden: DOMAIN + [/atlas-runtime/, /atlas-mission/],
      allowed_gems: %w[atlas-types atlas-ports]
    },
    "atlas-team" => {
      forbidden: DOMAIN + [/atlas-runtime/, /atlas-mission/, /atlas-supervisor/, /atlas-tools/],
      allowed_gems: %w[atlas-types atlas-ports atlas-workflow]
    },
    "atlas-runtime" => {
      forbidden: DOMAIN + [/atlas-mission/, /atlas-workflow/],
      allowed_gems: %w[atlas-types atlas-ports atlas-events atlas-response]
    },
    "atlas-mission" => {
      forbidden: DOMAIN + [/atlas-runtime/, /atlas-tools/],
      allowed_gems: %w[atlas-types atlas-ports atlas-events atlas-workflow]
    },
    "atlas-response" => {
      forbidden: DOMAIN + [/atlas-runtime/, /atlas-mission/, /atlas-workflow/, /atlas-tools/],
      allowed_gems: ["atlas-types"]
    },
    "atlas-tools" => {
      forbidden: DOMAIN + [/atlas-runtime/, /atlas-mission/, /atlas-workflow/],
      allowed_gems: %w[atlas-types atlas-ports atlas-response]
    },
    "atlas-supervisor" => {
      forbidden: SURFACES,
      allowed_gems: %w[
        atlas-types atlas-ports atlas-workflow atlas-mission atlas-runtime atlas-tools atlas-team
        atlas-memory atlas-context atlas-router atlas-eval atlas-mcp atlas-swarm atlas-plugins
      ]
    },
    "atlas-swarm" => {
      forbidden: SURFACES + [/atlas-runtime/, /atlas-workflow/, /atlas-tools/, /atlas-supervisor/],
      allowed_gems: %w[atlas-types atlas-ports atlas-mission]
    },
    "atlas-validator" => {
      forbidden: DOMAIN + [/atlas-runtime/, /atlas-mission/, /atlas-workflow/],
      allowed_gems: %w[atlas-types atlas-ports atlas-response atlas-tools]
    },
    "atlas-eval" => {
      forbidden: DOMAIN + [/atlas-runtime/, /atlas-tools/, /atlas-workflow/],
      allowed_gems: %w[atlas-types atlas-memory atlas-mission]
    },
    "atlas-router" => {
      forbidden: DOMAIN + [/atlas-runtime/, /atlas-mission/, /atlas-workflow/],
      allowed_gems: %w[atlas-types atlas-response]
    },
    "atlas-plugins" => {
      forbidden: DOMAIN + [/atlas-runtime/, /atlas-mission/, /atlas-workflow/, /atlas-tools/],
      allowed_gems: %w[atlas-types atlas-ports]
    },
    "atlas-plugin-hermes-fc" => {
      forbidden: DOMAIN + [/atlas-runtime/, /atlas-mission/, /atlas-workflow/, /atlas-tools/],
      allowed_gems: %w[atlas-types atlas-plugins]
    },
    "atlas-plugin-caveman" => {
      forbidden: DOMAIN + [/atlas-runtime/, /atlas-mission/, /atlas-workflow/, /atlas-tools/],
      allowed_gems: %w[atlas-types atlas-plugins]
    },
    "atlas-plugin-codegraph" => {
      forbidden: DOMAIN + [/atlas-runtime/, /atlas-mission/, /atlas-workflow/, /atlas-tools/],
      allowed_gems: %w[atlas-types atlas-plugins]
    },
    "atlas-mcp" => {
      forbidden: DOMAIN + [/atlas-runtime/, /atlas-mission/, /atlas-workflow/],
      allowed_gems: %w[atlas-types atlas-ports atlas-response atlas-tools]
    },
    "atlas-cli" => {
      forbidden: [],
      allowed_gems: %w[
        atlas-types atlas-ports atlas-events atlas-response atlas-tools
        atlas-runtime atlas-workflow atlas-mission atlas-team atlas-supervisor atlas-swarm
        atlas-memory atlas-context atlas-gateway atlas-validator atlas-router
        atlas-plugins atlas-plugin-hermes-fc atlas-plugin-caveman atlas-plugin-codegraph
        atlas-eval atlas-mcp atlas-admin
      ]
    },
    "atlas-admin" => {
      forbidden: [/atlas-cli/],
      allowed_gems: %w[
        atlas-types atlas-ports atlas-mission atlas-memory atlas-response
        atlas-runtime atlas-supervisor atlas-plugins atlas-tools atlas-team atlas-gateway atlas-context
        atlas-swarm
      ]
    },
    "atlas-gateway" => {
      forbidden: [/atlas-cli/, %r{atlas[-/]swarm}],
      allowed_gems: %w[
        atlas-types atlas-ports atlas-runtime atlas-supervisor atlas-response atlas-context atlas-tools atlas-memory
        atlas-team atlas-plugins atlas-mcp
      ]
    }
  }.freeze

  REQUIRE_PATTERN = /
    \b(?:require|require_relative|load)\s+
    (?:
      ["']([^"']+)["']
    )
  /x

  REPO_ROOT = File.expand_path("../..", __dir__).freeze

  def call
    RULES.flat_map do |gem_name, rule|
      gem_dir = gem_lib_dir(gem_name)
      raise "Missing gem lib dir: #{gem_dir}" unless File.directory?(gem_dir)

      scan_gem(gem_name, gem_dir, rule)
    end
  end

  def gem_lib_dir(gem_name)
    File.join(REPO_ROOT, "gems", gem_name, "lib")
  end

  private

  def scan_gem(gem_name, gem_dir, rule)
    Dir.glob("#{gem_dir}/**/*.rb").flat_map do |file|
      check_file(gem_name, file, rule)
    end
  end

  def check_file(gem_name, file, rule)
    content = File.read(file)
    rel = file.sub(%r{.*gems/#{gem_name}/}, "#{gem_name}/")

    content.scan(REQUIRE_PATTERN).filter_map do |(target)|
      next unless boundary_violation?(target, rule)

      "#{rel} requires forbidden target `#{target}`"
    end
  end

  def boundary_violation?(target, rule)
    rule[:forbidden].any? { |pattern| target.match?(pattern) }
  end
end
