# frozen_string_literal: true

require "fileutils"

module Atlas
  module CLI
    module EnvFile
      module_function

      def load!(path = default_path)
        return unless path && File.file?(path)

        File.foreach(path) do |line|
          stripped = line.strip
          next if stripped.empty? || stripped.start_with?("#")

          key, value = stripped.split("=", 2)
          next if key.nil? || value.nil?

          key = key.strip
          value = value.strip.gsub(/\A["']|["']\z/, "")
          ENV[key] = value if ENV[key].to_s.empty?
        end
      end

      def copy_example!(repo_root)
        dest = File.join(repo_root, ".env")
        example = File.join(repo_root, ".env.example")
        return :exists if File.file?(dest)
        return :missing_example unless File.file?(example)

        FileUtils.cp(example, dest)
        :created
      end

      def set_var!(path, key, value)
        content = File.file?(path) ? File.read(path) : ""
        pattern = /^#{Regexp.escape(key)}=.*$/
        if content.match?(pattern)
          content = content.sub(pattern, "#{key}=#{value}")
        else
          content += "\n" unless content.empty? || content.end_with?("\n")
          content += "#{key}=#{value}\n"
        end
        File.write(path, content)
        value
      end

      def default_path
        File.join(Dir.pwd, ".env")
      end
    end
  end
end
