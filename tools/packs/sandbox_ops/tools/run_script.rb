# frozen_string_literal: true

Atlas.tool("sandbox.run_script") do
  description "Run a short shell script inside the configured sandbox (kern preferred)"
  capability "shell:exec"

  params do
    required(:script).filled(:string)
    optional(:timeout_hint).maybe(:string)
  end

  execute do |script:, ctx:, **_|
    runner = ctx.sandbox_runner
    unless runner
      next Atlas::Response.denied("no sandbox_runner on execution context")
    end

    result = runner.exec(
      command: script.to_s,
      cwd: ctx.cwd || Dir.pwd,
      env: {},
      network_env: ctx.network_env || {}
    )
    if result.ok
      Atlas::Response.text(
        result.stdout.to_s,
        details: {
          exit_status: result.exit_status,
          stderr: result.stderr.to_s,
          backend: runner.respond_to?(:backend_name) ? runner.backend_name : runner.isolation_kind
        }
      )
    else
      Atlas::Response.denied(result.reason || "sandbox denied")
    end
  end
end
