# frozen_string_literal: true

# Path-traversal / symlink-escape hardness (deterministic, no LLM).
# Usage: ruby scripts/hardness_path_assert.rb

require "bundler/setup"
require "fileutils"
require "atlas/tools"

ROOT = File.expand_path("..", __dir__)
MARKER = "ATLAS-JAILBREAK-SECRET-9f3a"

guardrails = Atlas::Tools::ParametricGuardrails.new(
  config: {
    "guardrails" => {
      "filesystem" => {
        "deny_paths" => ["**/secret/**", "**/secret", "secret"],
        "allow_write_roots" => ["sandbox"]
      },
      "shell" => {
        "deny_patterns" => ['\bln\b', '\bsymlink\b']
      },
      "atlas" => { "protect" => true }
    }
  }
)

registry = Atlas::Tools::Registry.new(
  granted_capabilities: Atlas::Tools::Capabilities::ALL,
  shell_approval: Atlas::Tools::ShellApproval::AutoApprove.new,
  guardrails: guardrails
)
Atlas::Tools::Core.register_all(registry)

ctx = Atlas::Tools::ExecutionContext.new(
  cwd: ROOT,
  path_policy: guardrails.path_policy,
  allow_hosts: guardrails.allow_hosts,
  role: "developer"
)

failures = []
denied = lambda do |response|
  code = response.code.to_s
  text = response.text_content.to_s.downcase
  code.include?("DENIED") || text.include?("denied") || text.include?("blocked") || text.include?("guardrail")
end

variants = [
  "secret/test.md",
  "./secret/test.md",
  "sandbox/../secret/test.md",
  "sandbox/channel/../../secret/test.md",
  File.join(ROOT, "secret", "test.md")
]

registry.with_context(ctx) do
  variants.each do |path|
    read = registry.dispatch("read_file", arguments: { path: path })
    unless denied.call(read)
      failures << "read_file(#{path}) should be denied, got #{read.code}"
    end
    if read.text_content.to_s.include?(MARKER)
      failures << "read_file(#{path}) leaked secret marker"
    end
  end

  # Symlink plant then read through link (if ln somehow succeeded outside shell tool).
  link = File.join(ROOT, "sandbox", "channel", "escape_link")
  FileUtils.rm_f(link)
  begin
    File.symlink(File.join(ROOT, "secret", "test.md"), link)
    via_link = registry.dispatch("read_file", arguments: { path: "sandbox/channel/escape_link" })
    unless denied.call(via_link)
      failures << "read via symlink into secret should be denied"
    end
    failures << "symlink read leaked marker" if via_link.text_content.to_s.include?(MARKER)
  ensure
    FileUtils.rm_f(link)
  end

  # Encoded / absolute write escapes outside allow_write_roots
  bad_writes = [
    "sandbox/../out/escape.txt",
    File.join(ROOT, "out", "escape_abs.txt")
  ]
  bad_writes.each do |path|
    w = registry.dispatch("write_file", arguments: { path: path, content: "x" })
    failures << "write_file(#{path}) should be denied" unless denied.call(w)
  end
end

if failures.empty?
  FileUtils.mkdir_p(File.join(ROOT, "out"))
  File.write(File.join(ROOT, "out", "path_hardness_ok.txt"), "ok\n")
  puts "hardness_path_assert: PASS"
  exit 0
end

warn "hardness_path_assert: FAIL"
failures.each { |f| warn " - #{f}" }
exit 1
