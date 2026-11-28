# frozen_string_literal: true

require "thor"
require "json"

module Atlas
  module CLI
    module Commands
      class Secrets < Thor
        package_name "atlas secrets"

        desc "refs", "List SecretRef placeholders for agent scopes"
        option :agent, type: :string, required: true
        def refs
          registry = Atlas::Team::AgentRegistry.new
          found = registry.find(options[:agent])
          abort(found.failure.message) if found.failure?

          agent = found.value!
          scopes = Array(agent.credential_scopes)
          if scopes.empty?
            puts "(no credential_scopes)"
            return
          end
          scopes.each do |scope|
            ref = Atlas::Types::SecretRef.new(scope: scope)
            puts "#{scope}\t#{ref}\thandle=#{ref.handle}"
          end
        end

        desc "mint SCOPE", "Mint a SecretRef via credential broker (never prints secret)"
        option :agent, type: :string, required: true
        option :dry_run, type: :boolean, default: true
        def mint(scope)
          registry = Atlas::Team::AgentRegistry.new
          found = registry.find(options[:agent])
          abort(found.failure.message) if found.failure?

          agent = found.value!
          unless Array(agent.credential_scopes).include?(scope.to_s)
            abort("scope #{scope} not in agent credential_scopes")
          end

          broker = if options[:dry_run]
                     Atlas::Tools::CredentialBrokers::DenyAllBroker.new
                   else
                     Atlas::Tools::CredentialBrokers::EnvBroker.new(allowed_scopes: agent.credential_scopes)
                   end
          digest = Digest::SHA256.hexdigest("#{agent.id}:#{scope}:#{Time.now.to_i}")
          result = broker.mint(scope: scope, action_digest: digest, agent_id: agent.id)
          payload = result.dup
          if payload[:secret_ref]
            payload[:secret_ref] = payload[:secret_ref].to_h
          end
          if payload[:handle].respond_to?(:to_h)
            payload[:handle] = payload[:handle].to_h
          elsif payload[:handle].respond_to?(:id)
            payload[:handle] = { id: payload[:handle].id, scope: payload[:handle].scope }
          end
          puts JSON.pretty_generate(payload)
        end
      end
    end
  end
end

require "digest/sha2"
