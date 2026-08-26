# frozen_string_literal: true

module Atlas
  module Tools
    module ShellFilter
      BLOCKLIST = [
        %r{\brm\s+-rf\s+/}i,
        %r{\brm\s+-rf\s+/\s}i,
        %r{\bmkfs\b}i,
        %r{\bdd\s+if=}i,
        %r{:\(\)\s*\{\s*:\|\:&\s*\};:}i,
        %r{curl\s+.+\|\s*(ba)?sh}i,
        %r{wget\s+.+\|\s*(ba)?sh}i,
        %r{\bchmod\s+-R\s+777\s+/}i,
        %r{>\s*/dev/sd}i,
        %r{\bln\b}i,
        %r{\bsymlink\b}i
      ].freeze

      SUSPICIOUS = [
        %r{sudo\s+}i,
        %r{\bchmod\s+777\b}i,
        %r{\bchown\s+-R\b}i
      ].freeze

      URL_RE = %r{(?:https?|ftp)://([^\s/"'<>]+)}i

      module_function

      def blocked?(command, allow_hosts: nil, path_policy: nil, cwd: Dir.pwd)
        cmd = command.to_s
        return true if BLOCKLIST.any? { |pattern| cmd.match?(pattern) }
        return true if hosts_blocked?(cmd, allow_hosts)
        return true if paths_blocked?(cmd, path_policy, cwd)

        false
      end

      def suspicious?(command)
        cmd = command.to_s
        SUSPICIOUS.any? { |pattern| cmd.match?(pattern) }
      end

      def requires_approval?(command, allow_hosts: nil, path_policy: nil, cwd: Dir.pwd)
        blocked?(command, allow_hosts: allow_hosts, path_policy: path_policy, cwd: cwd) ||
          suspicious?(command)
      end

      def host_allowed?(host, allow_hosts)
        list = Array(allow_hosts).map(&:to_s).reject(&:empty?)
        return true if list.empty?

        hostname = host.to_s.downcase.split(":").first
        list.any? { |pattern| host_match?(hostname, pattern.downcase) }
      end

      def hosts_blocked?(command, allow_hosts)
        list = Array(allow_hosts).map(&:to_s).reject(&:empty?)
        return false if list.empty?

        command.to_s.scan(URL_RE).flatten.any? { |host| !host_allowed?(host, list) }
      end

      def paths_blocked?(command, path_policy, cwd)
        return false unless path_policy

        # Absolute paths and ~/… in the command line.
        candidates = command.to_s.scan(%r{(?:~|/)?(?:[\w.-]+/)+[\w.-]+|~/[\w./-]+|/[^\s;"']+})
        candidates.any? { |path| path_policy.denied?(path, cwd: cwd) }
      end

      def host_match?(hostname, pattern)
        if pattern.start_with?("*.")
          suffix = pattern[1..] # .kisscoding.com
          hostname == pattern[2..] || hostname.end_with?(suffix)
        else
          hostname == pattern
        end
      end
    end
  end
end
