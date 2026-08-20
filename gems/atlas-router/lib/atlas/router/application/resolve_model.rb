# frozen_string_literal: true

module Atlas
  module Router
    class ResolveModel
      include Atlas::Types::ResultMixin

      ModelSpec = Data.define(:model, :rule_matched)

      def initialize(config: nil, config_path: nil, classifier: nil)
        @config = config || load_config(config_path)
        @classifier = classifier
      end

      def call(task: {}, mission: nil, budget_state: nil)
        role = extract(task, :task_role) || extract(task, :role)
        task_type = extract(task, :task_type) || extract(task, :type)

        if role.nil? && task_type.nil?
          classified = classify_task(task)
          role = classified && (classified[:task_role] || classified["task_role"])
          task_type = classified && (classified[:task_type] || classified["task_type"])
        end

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

      def classifier_enabled?
        return true if ENV["ATLAS_ROUTER_CLASSIFIER"] == "1"

        value = classifier_config["enabled"] || classifier_config[:enabled]
        value == true || value.to_s == "1" || value.to_s == "true"
      end

      def classifier_model
        classifier_config["model"] || classifier_config[:model] || "openai/gpt-4o-mini"
      end

      def known_labels
        roles = []
        types = []
        rules.each do |rule|
          match = rule["match"] || rule[:match] || {}
          roles << (match["task_role"] || match[:task_role])
          types << (match["task_type"] || match[:task_type])
        end
        { task_roles: roles.compact.uniq, task_types: types.compact.uniq }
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

      def classify_task(task)
        return nil unless @classifier

        @classifier.call(task: task, labels: known_labels)
      rescue StandardError
        nil
      end

      def classifier_config
        router = @config["router"] || @config[:router] || @config
        router["classifier"] || router[:classifier] || {}
      end
    end
  end
end
