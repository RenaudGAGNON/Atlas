# frozen_string_literal: true

module Atlas
  module Router
    class ResolveModel
      include Atlas::Types::ResultMixin

      ModelSpec = Data.define(:model, :rule_matched)

      def initialize(config: nil, config_path: nil)
        @config = config || load_config(config_path)
      end

      def call(task: {}, mission: nil, budget_state: nil)
        role = extract(task, :task_role) || extract(task, :role)
        task_type = extract(task, :task_type) || extract(task, :type)

        model = match_rule(role: role, task_type: task_type) ||
                mission_default(mission) ||
                global_default

        success(ModelSpec.new(model: model, rule_matched: role || task_type))
      end

      def fallback_chain
        Array(@config.dig("fallback") || @config.dig(:fallback))
      end

      def budget_config
        @config.dig("budget") || @config.dig(:budget) || {}
      end

      private

      def load_config(config_path)
        path = config_path || default_config_path
        return {} unless path && File.file?(path)

        YAML.safe_load_file(path, symbolize_names: false) || {}
      rescue StandardError
        {}
      end

      def default_config_path
        env = ENV.fetch("ATLAS_ROUTER_CONFIG", nil)
        return env if env && File.file?(env)

        dir = __dir__
        8.times do
          candidate = File.join(dir, "config/router.yml")
          return candidate if File.file?(candidate)

          parent = File.dirname(dir)
          break if parent == dir

          dir = parent
        end

        File.expand_path("~/.atlas/config.yml")
      end

      def rules
        router = @config["router"] || @config[:router] || @config
        Array(router["rules"] || router[:rules])
      end

      def match_rule(role:, task_type:)
        rules.each do |rule|
          match = rule["match"] || rule[:match] || {}
          if role && (match["task_role"] || match[:task_role]) == role.to_s
            return rule["model"] || rule[:model]
          end
          if task_type && (match["task_type"] || match[:task_type]) == task_type.to_s
            return rule["model"] || rule[:model]
          end
        end
        nil
      end

      def mission_default(mission)
        return nil unless mission

        mission.constraints["model"] || mission.constraints[:model]
      end

      def global_default
        router = @config["router"] || @config[:router] || @config
        router["default_model"] || router[:default_model] || "openai/gpt-4o-mini"
      end

      def extract(hash, key)
        hash[key] || hash[key.to_s]
      end
    end
  end
end
