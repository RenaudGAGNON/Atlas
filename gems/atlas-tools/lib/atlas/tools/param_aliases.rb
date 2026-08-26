# frozen_string_literal: true

module Atlas
  module Tools
    # Maps common LLM argument aliases onto canonical Dry::Schema keys.
    # Keeps tool contracts strict while tolerating provider/model naming drift.
    module ParamAliases
      MAP = {
        "path" => %w[file filepath file_path filename target],
        "content" => %w[text body data contents],
        "command" => %w[cmd shell_command],
        "pattern" => %w[regex regexp query],
        "message" => %w[text msg]
      }.freeze

      module_function

      def apply(arguments)
        hash = arguments.is_a?(Hash) ? arguments.transform_keys(&:to_s) : {}
        MAP.each do |canonical, aliases|
          next if present?(hash[canonical])

          aliases.each do |alt|
            next unless present?(hash[alt])

            hash[canonical] = hash[alt]
            break
          end
        end
        hash
      end

      def present?(value)
        !value.nil? && !(value.respond_to?(:empty?) && value.empty?)
      end
      private_class_method :present?
    end
  end
end
