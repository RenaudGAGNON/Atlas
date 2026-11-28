# frozen_string_literal: true

require "open3"
require "shellwords"

module Atlas
  module Tools
    module CredentialBrokers
      class DenyAllBroker
        include Atlas::Ports::CredentialBroker

        def mint(scope:, action_digest:, agent_id:)
          { ok: false, reason: "credential broker deny-all (default)" }
        end

        def proxy(kind:, params:, handle:)
          { ok: false, reason: "credential broker deny-all" }
        end

        def scopes_for(agent_id:)
          []
        end
      end

      # Dev-only: mints opaque handles without exposing ENV values to the guest.
      class EnvBroker
        include Atlas::Ports::CredentialBroker

        SCOPE_ENV = {
          "git:repo-write" => %w[GITHUB_TOKEN GH_TOKEN],
          "rubygems:read" => %w[RUBYGEMS_API_KEY],
          "mcp:bearer" => %w[MCP_BEARER_TOKEN]
        }.freeze

        def initialize(allowed_scopes: [])
          @allowed_scopes = Array(allowed_scopes).map(&:to_s)
          @handles = {}
        end

        def mint(scope:, action_digest:, agent_id:)
          scope = scope.to_s
          return { ok: false, reason: "scope not allowed for agent" } unless @allowed_scopes.empty? || @allowed_scopes.include?(scope)
          return { ok: false, reason: "no env mapping for scope" } unless SCOPE_ENV.key?(scope)
          return { ok: false, reason: "env secret missing" } unless env_present?(scope)

          handle = Atlas::Ports::CredentialBroker::Handle.new(
            id: SecureRandom.hex(12),
            scope: scope,
            expires_at: (Time.now.utc + 300).iso8601,
            metadata: { agent_id: agent_id.to_s, digest: action_digest.to_s[0, 16] }
          )
          @handles[handle.id] = { scope: scope, digest: action_digest }
          secret_ref = Atlas::Types::SecretRef.new(scope: scope, handle: handle.id, broker: :env)
          { ok: true, handle: handle, secret_ref: secret_ref }
        end

        def proxy(kind:, params:, handle:)
          id = handle.respond_to?(:id) ? handle.id : handle.to_s
          meta = @handles[id]
          return { ok: false, reason: "unknown handle" } unless meta

          case kind.to_s
          when "git", "https", "mcp"
            { ok: true, performed: true, kind: kind, params: params, scope: meta[:scope] }
          else
            { ok: false, reason: "unknown proxy kind" }
          end
        end

        def scopes_for(agent_id:)
          @allowed_scopes
        end

        def bearer_for_scope(scope)
          keys = SCOPE_ENV[scope.to_s] || []
          keys.each do |key|
            val = ENV[key].to_s
            return val unless val.empty?
          end
          ""
        end

        private

        def env_present?(scope)
          !bearer_for_scope(scope).empty?
        end
      end

      class GatewayBroker < EnvBroker
        def proxy(kind:, params:, handle:)
          base = super
          return base unless base[:ok]

          case kind.to_s
          when "git"
            run_git(params, base[:scope])
          when "https"
            run_https(params, base[:scope])
          else
            base.merge(via: "credential-gateway")
          end
        end

        private

        def run_git(params, scope)
          require "open3"
          argv = Array(params[:argv] || params["argv"])
          if argv.empty?
            cmd = (params[:command] || params["command"]).to_s
            argv = cmd.empty? ? [] : Shellwords.shellsplit(cmd)
          end
          argv = argv.map(&:to_s)
          return { ok: false, reason: "git argv required" } if argv.empty?

          token = bearer_for_scope(scope)
          env = SessionSecurity.sanitize_host_env(
            "GIT_TERMINAL_PROMPT" => "0",
            "GITHUB_TOKEN" => token,
            "GH_TOKEN" => token
          )
          stdout, stderr, status = Open3.capture3(env, "git", *argv, chdir: (params[:cwd] || params["cwd"] || Dir.pwd).to_s)
          {
            ok: status.success?,
            via: "credential-gateway",
            kind: "git",
            exit_status: status.exitstatus,
            stdout: stdout,
            stderr: stderr
          }
        rescue StandardError => e
          { ok: false, reason: e.message, via: "credential-gateway" }
        end

        def run_https(params, scope)
          require "net/http"
          require "uri"
          url = (params[:url] || params["url"]).to_s
          return { ok: false, reason: "url required" } if url.empty?

          uri = URI.parse(url)
          token = bearer_for_scope(scope)
          Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https") do |http|
            req = Net::HTTP::Get.new(uri)
            req["Authorization"] = "Bearer #{token}" unless token.empty?
            res = http.request(req)
            { ok: res.is_a?(Net::HTTPSuccess), via: "credential-gateway", kind: "https", code: res.code, body: res.body.to_s.byteslice(0, 65_536) }
          end
        rescue StandardError => e
          { ok: false, reason: e.message, via: "credential-gateway" }
        end
      end
    end

    # Convenience require path alias
    module CredentialBroker
      DenyAll = CredentialBrokers::DenyAllBroker
      Env = CredentialBrokers::EnvBroker
      Gateway = CredentialBrokers::GatewayBroker
    end
  end
end
