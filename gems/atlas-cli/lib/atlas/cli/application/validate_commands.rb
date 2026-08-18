# frozen_string_literal: true

require "thor"

module Atlas
  module CLI
    module Commands
      module Validate
        module_function

        def run(paths:, watch: false, interval: 1.0)
          target_paths = Array(paths).empty? ? [File.expand_path("gems/atlas-tools/lib", Dir.pwd)] : paths
          code = validate_paths(target_paths)
          return code unless watch

          watcher = Atlas::Validator::FileWatcher.new(paths: target_paths, interval: interval)
          puts "Watching #{target_paths.join(', ')} (interval #{interval}s)"
          watcher.watch do
            validate_paths(target_paths)
          end
        end

        def validate_paths(target_paths)
          require "atlas/validator"

          registry_result = Atlas::Validator::ValidateRegistry.new.call
          unless registry_result.success?
            registry_result.failure.each { |err| warn "[registry] #{err[:name]}: #{err[:issues].join(', ')}" }
            return 1
          end

          file_result = Atlas::Validator::ValidateTools.new.call(paths: target_paths)
          if file_result.failure?
            Array(file_result.failure).each { |err| warn "[#{err.check}] #{err.path}: #{err.message}" }
            return 1
          end

          publisher = Atlas::Validator::RedisReloadPublisher.new
          publisher.publish(kind: "tools")
          puts "Validation OK (#{file_result.value![:results].size} checks)"
          0
        end
      end

      class Plugins < Thor
        desc "list", "List loaded plugins"
        def list
          require "atlas/plugins"
          require "atlas/plugin/hermes_fc"
          require "atlas/plugin/caveman"
          require "atlas/plugin/codegraph"

          loader = Atlas::Plugins::Loader.new
          loader.load_all!

          Atlas::Plugin.registry.list.each do |entry|
            hooks = entry.hooks.keys.join(", ")
            puts "#{entry.name} hooks=[#{hooks}]"
          end
        end
      end
    end
  end
end
