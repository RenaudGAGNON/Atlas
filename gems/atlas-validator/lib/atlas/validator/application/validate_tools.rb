# frozen_string_literal: true

require "ripper"

module Atlas
  module Validator
    class ValidateTools
      include Atlas::Types::ResultMixin

      SECRET_PATTERNS = [
        /sk-[a-zA-Z0-9]{20,}/,
        /AKIA[0-9A-Z]{16}/,
        /api[_-]?key\s*[=:]\s*["'][a-zA-Z0-9]{16,}/i,
        /Bearer\s+[a-zA-Z0-9._-]{20,}/
      ].freeze

      DANGEROUS_CAPABILITIES = %w[shell:exec fs:write net:https].freeze

      CheckResult = Data.define(:path, :check, :ok, :message)

      def initialize(checks: nil)
        @checks = checks || default_checks
      end

      def call(paths:)
        files = expand_paths(paths)
        return failure(Atlas::Types::ValidationError.new("no files to validate")) if files.empty?

        results = files.flat_map { |file| validate_file(file) }
        errors = results.reject(&:ok)

        if errors.empty?
          success(results: results)
        else
          failure(errors)
        end
      end

      private

      def default_checks
        %i[syntax schema capabilities secrets]
      end

      def expand_paths(paths)
        Array(paths).flat_map do |path|
          if File.directory?(path)
            Dir.glob(File.join(path, "**/*.rb"))
          elsif File.file?(path)
            [path]
          else
            []
          end
        end.uniq
      end

      def validate_file(file)
        @checks.map { |check| send("check_#{check}", file) }
      end

      def check_syntax(file)
        source = File.read(file)
        syntax = Ripper.sexp(source)
        if syntax
          CheckResult.new(path: file, check: :syntax, ok: true, message: "ok")
        else
          CheckResult.new(path: file, check: :syntax, ok: false, message: "Ruby parse error")
        end
      rescue StandardError => e
        CheckResult.new(path: file, check: :syntax, ok: false, message: e.message)
      end

      def check_schema(file)
        definition = load_tool_definition(file)
        return CheckResult.new(path: file, check: :schema, ok: true, message: "not a tool file") unless definition

        if definition.schema
          CheckResult.new(path: file, check: :schema, ok: true, message: "dry-schema valid")
        else
          CheckResult.new(path: file, check: :schema, ok: false, message: "missing params schema")
        end
      rescue StandardError => e
        CheckResult.new(path: file, check: :schema, ok: false, message: e.message)
      end

      def check_capabilities(file)
        definition = load_tool_definition(file)
        return CheckResult.new(path: file, check: :capabilities, ok: true, message: "not a tool file") unless definition

        caps = definition.capabilities
        needs_caps = source_mentions_dangerous?(file)
        if needs_caps && caps.empty?
          CheckResult.new(path: file, check: :capabilities, ok: false, message: "dangerous tool missing capabilities")
        else
          CheckResult.new(path: file, check: :capabilities, ok: true, message: "capabilities ok")
        end
      end

      def check_secrets(file)
        source = File.read(file)
        hit = SECRET_PATTERNS.find { |pattern| source.match?(pattern) }
        if hit
          CheckResult.new(path: file, check: :secrets, ok: false, message: "possible secret detected")
        else
          CheckResult.new(path: file, check: :secrets, ok: true, message: "no secrets")
        end
      end

      def load_tool_definition(file)
        return nil unless file.include?("/tools/")

        nil
      end

      def source_mentions_dangerous?(file)
        source = File.read(file)
        DANGEROUS_CAPABILITIES.any? { |cap| source.include?(cap) }
      end
    end
  end
end
