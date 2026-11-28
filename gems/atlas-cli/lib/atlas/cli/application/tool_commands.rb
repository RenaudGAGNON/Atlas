# frozen_string_literal: true

require "thor"
require "json"
require "yaml"

module Atlas
  module CLI
    module Commands
      class Tool < Thor
        package_name "atlas tool"

        desc "list", "List core + pack tools"
        option :json, type: :boolean, default: false
        def list
          registry = Atlas::Tools::Boot.default_registry
          packs = Atlas::Tools::ToolPackLoader.new.discover
          if options[:json]
            puts JSON.pretty_generate(
              tools: registry.list,
              packs: packs.map { |p| { id: p.id, version: p.version, tools: p.tools.map(&:name) } }
            )
          else
            packs.each do |pack|
              puts "## pack #{pack.id} v#{pack.version}"
              pack.tools.each { |t| puts "  #{t.name}\t#{t.description}" }
            end
            puts "## registered"
            registry.list.each { |name| puts "  #{name}" }
          end
        end

        desc "show NAME", "Show tool definition (schema + pack)"
        def show(name)
          registry = Atlas::Tools::Boot.default_registry
          definition = registry.definition_for(name)
          abort("unknown tool: #{name}") unless definition

          pack = Atlas::Tools::ToolPackLoader.new.pack_for_tool(name)
          payload = {
            name: definition.name,
            description: definition.description,
            capabilities: definition.capabilities,
            schema: definition.json_schema,
            pack: pack && { id: pack.id, version: pack.version, roles: pack.roles, agents: pack.agents }
          }
          puts JSON.pretty_generate(payload)
        end

        desc "doctor", "Check Firecracker / kern / container sandbox backends"
        def doctor
          require "atlas/tools"
          kern = Atlas::Tools::Sandbox::KernSandbox.new
          container = Atlas::Tools::Sandbox::ContainerSandbox.new
          microvm = Atlas::Tools::Sandbox::MicrovmSandbox.new
          rows = [
            {
              backend: "firecracker",
              isolation: "microvm",
              available: microvm.available?,
              note: microvm.available? ? "preferred strong sandbox (untrusted)" : "missing: #{microvm.missing.join(', ')} — bin/install-firecracker"
            },
            {
              backend: "kern",
              isolation: "container",
              available: kern.available?,
              note: kern.available? ? "optional fast container path" : "optional — https://getkern.dev/#install (not a Firecracker replacement)"
            },
            {
              backend: "podman/docker",
              isolation: "container",
              available: container.available?,
              note: "container fallback when kern absent"
            }
          ]
          puts JSON.pretty_generate(rows)
        end
      end
    end
  end
end
