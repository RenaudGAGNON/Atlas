# frozen_string_literal: true

require "yaml"

module Atlas
  module Router
    # Builds a decision engine from config/decision.yml.
    #
    # api:
    #   systemone — native llama.cpp Decision Models (Laya) via POST /v1/systemone
    #   chat      — Jev-like JSON over chat/completions (any instruct LLM)
    class DecisionFactory
      DEFAULT_PATH = "config/decision.yml"

      Config = Data.define(
        :enabled,
        :model_ref,
        :api,
        :timeout,
        :temperature,
        :addressed_threshold,
        :run_threshold,
        :turn_gate_enabled,
        :stop_confidence_min,
        :classifier_confidence_min,
        :max_batch_items
      )

      def self.load_config(config_root: Dir.pwd, path: DEFAULT_PATH)
        file = File.join(config_root, path)
        raw = File.file?(file) ? (YAML.safe_load_file(file) || {}) : {}
        decision = raw["decision"] || raw[:decision] || {}
        Config.new(
          enabled: truthy?(decision.fetch("enabled", false)),
          model_ref: decision.fetch("model", "jev-classifier").to_s,
          api: decision.fetch("api", "systemone").to_s,
          timeout: decision.fetch("timeout", SystemOneEngine::DEFAULT_TIMEOUT).to_f,
          temperature: decision.fetch("temperature", 0).to_f,
          addressed_threshold: decision.fetch("addressed_threshold", 0.45).to_f,
          run_threshold: decision.fetch("run_threshold", 0.5).to_f,
          turn_gate_enabled: truthy?(decision.fetch("turn_gate_enabled", false)),
          stop_confidence_min: decision.fetch("stop_confidence_min", 0.55).to_f,
          classifier_confidence_min: decision.fetch(
            "classifier_confidence_min",
            JevLikeClassifier::DEFAULT_CONFIDENCE_MIN
          ).to_f,
          max_batch_items: decision.fetch("max_batch_items", DecideBatch::DEFAULT_MAX_ITEMS).to_i
        )
      end

      def self.truthy?(value)
        value == true || value.to_s == "true" || value.to_s == "1"
      end

      def self.build_engine(complete:, model:, timeout: JevLikeEngine::DEFAULT_TIMEOUT, temperature: 0)
        JevLikeEngine.new(complete: complete, model: model, timeout: timeout, temperature: temperature)
      end

      # Convenience when atlas-runtime ModelResolver is available.
      def self.build_from_resolver(config_root: Dir.pwd, resolver: nil)
        cfg = load_config(config_root: config_root)
        return nil unless cfg.enabled

        resolver ||= Atlas::Runtime::ModelResolver.new(config_root: config_root)
        resolved = resolver.resolve(cfg.model_ref)
        engine = build_engine_for(cfg, resolved)
        { config: cfg, engine: engine, resolved: resolved }
      end

      def self.build_engine_for(cfg, resolved)
        case cfg.api
        when "systemone", "system_one", "laya", "native"
          base_url, api_key = systemone_endpoint(resolved)
          SystemOneEngine.new(
            base_url: base_url,
            model: resolved.model,
            api_key: api_key,
            timeout: cfg.timeout
          )
        else
          complete = lambda { |messages:, model:|
            resolved.provider.complete(messages: messages, model: model, stream: false)
          }
          build_engine(
            complete: complete,
            model: resolved.model,
            timeout: cfg.timeout,
            temperature: cfg.temperature
          )
        end
      end

      def self.systemone_endpoint(resolved)
        provider = resolved.provider
        base = provider.instance_variable_get(:@base_url).to_s
        key = provider.instance_variable_get(:@api_key).to_s
        base = "http://127.0.0.1:8089/v1" if base.empty?
        key = "local" if key.empty?
        [base.chomp("/"), key]
      end
      private_class_method :systemone_endpoint

      def self.build_turn_gate(config_root: Dir.pwd, resolver: nil)
        pack = build_from_resolver(config_root: config_root, resolver: resolver)
        return nil if pack.nil?
        return nil unless pack[:config].turn_gate_enabled

        TurnGate.new(
          engine: pack[:engine],
          addressed_threshold: pack[:config].addressed_threshold,
          run_threshold: pack[:config].run_threshold,
          stop_confidence_min: pack[:config].stop_confidence_min,
          model: pack[:resolved].model
        )
      end

      def self.build_classifier(config_root: Dir.pwd, resolver: nil)
        pack = build_from_resolver(config_root: config_root, resolver: resolver)
        return nil if pack.nil?

        JevLikeClassifier.new(
          engine: pack[:engine],
          model: pack[:resolved].model,
          confidence_min: pack[:config].classifier_confidence_min
        )
      end

      def self.build_batch(config_root: Dir.pwd, resolver: nil)
        pack = build_from_resolver(config_root: config_root, resolver: resolver)
        return nil if pack.nil?

        DecideBatch.new(engine: pack[:engine], max_items: pack[:config].max_batch_items)
      end

      def self.build_resolve_model(config_root: Dir.pwd, resolver: nil)
        classifier = build_classifier(config_root: config_root, resolver: resolver)
        ResolveModel.new(classifier: classifier)
      end
    end
  end
end
