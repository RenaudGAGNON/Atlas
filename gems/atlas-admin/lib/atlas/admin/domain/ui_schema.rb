# frozen_string_literal: true

require "yaml"

module Atlas
  module Admin
    class UiSchema
      def initialize(config_root: Dir.pwd)
        @config_root = config_root
      end

      def load(name)
        path = File.join(@config_root, "config/ui/#{name}.yml")
        raise Errno::ENOENT, path unless File.file?(path)

        data = YAML.safe_load_file(path, symbolize_names: true) || {}
        deep_stringify(data)
      end

      private

      def deep_stringify(value)
        case value
        when Hash
          value.each_with_object({}) do |(k, v), acc|
            acc[k.to_s] = deep_stringify(v)
          end
        when Array
          value.map { |v| deep_stringify(v) }
        else
          value
        end
      end
    end
  end
end
