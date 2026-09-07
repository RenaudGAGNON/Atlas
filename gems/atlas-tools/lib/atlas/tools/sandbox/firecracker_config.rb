# frozen_string_literal: true

require "yaml"

module Atlas
  module Tools
    module Sandbox
      # Loads config/sandbox/firecracker.yml + ATLAS_FC_* env / paths.env
      class FirecrackerConfig
        DEFAULTS = {
          "home" => "~/.atlas/firecracker",
          "firecracker_bin" => "~/.atlas/firecracker/bin/firecracker",
          "jailer_bin" => "~/.atlas/firecracker/bin/jailer",
          "kernel" => "~/.atlas/firecracker/images/vmlinux.bin",
          "rootfs" => "~/.atlas/firecracker/images/atlas-agent.rootfs.ext4",
          "vcpus" => 1,
          "mem_size_mib" => 256,
          "use_jailer" => false,
          "jailer_chroot_base" => "/srv/jailer",
          "boot_args" => "console=ttyS0 reboot=k panic=1 pci=off init=/sbin/atlas-init",
          "exec_timeout_seconds" => 60,
          "workspace_size_mb" => 512
        }.freeze

        def self.load(path: nil)
          new(path: path)
        end

        def initialize(path: nil)
          @raw = DEFAULTS.merge(load_yaml(path)).merge(env_overrides)
          apply_paths_env!
        end

        def firecracker_bin = expand(@raw["firecracker_bin"])
        def jailer_bin = expand(@raw["jailer_bin"])
        def kernel = expand(@raw["kernel"])
        def rootfs = expand(@raw["rootfs"])
        def home = expand(@raw["home"])
        def vcpus = Integer(@raw["vcpus"] || 1)
        def mem_size_mib = Integer(@raw["mem_size_mib"] || 256)
        def use_jailer? = @raw["use_jailer"] == true || ENV["ATLAS_FC_USE_JAILER"] == "1"
        def jailer_chroot_base = expand(@raw["jailer_chroot_base"])
        def boot_args = @raw["boot_args"].to_s
        def exec_timeout_seconds = Integer(@raw["exec_timeout_seconds"] || 60)
        def workspace_size_mb = Integer(@raw["workspace_size_mb"] || 512)

        def ready?
          missing_requirements.empty?
        end

        def missing_requirements
          miss = []
          miss << "/dev/kvm (KVM)" unless kvm?
          miss << "firecracker binary (#{firecracker_bin})" unless File.executable?(firecracker_bin)
          miss << "kernel (#{kernel})" unless File.file?(kernel)
          miss << "rootfs (#{rootfs})" unless File.file?(rootfs)
          miss << "mke2fs" unless mke2fs?
          miss
        end

        def kvm?
          File.exist?("/dev/kvm") && File.readable?("/dev/kvm") && File.writable?("/dev/kvm")
        end

        def mke2fs?
          return true if system("command", "-v", "mke2fs", out: File::NULL, err: File::NULL)

          %w[/usr/sbin/mke2fs /sbin/mke2fs].any? { |p| File.executable?(p) }
        end

        private

        def load_yaml(path)
          config_path = path || ENV["ATLAS_FC_CONFIG"] || default_config_path
          return {} unless config_path && File.file?(config_path)

          data = YAML.safe_load_file(config_path) || {}
          (data["firecracker"] || data).transform_keys(&:to_s)
        rescue StandardError
          {}
        end

        def default_config_path
          candidates = [
            File.expand_path("config/sandbox/firecracker.yml", Dir.pwd),
            File.expand_path("../../../../../../config/sandbox/firecracker.yml", __dir__)
          ]
          candidates.find { |p| File.file?(p) }
        end

        def env_overrides
          {
            "firecracker_bin" => ENV["ATLAS_FC_FIRECRACKER"],
            "jailer_bin" => ENV["ATLAS_FC_JAILER"],
            "kernel" => ENV["ATLAS_FC_KERNEL"],
            "rootfs" => ENV["ATLAS_FC_ROOTFS"],
            "home" => ENV["ATLAS_FC_HOME"]
          }.compact
        end

        def apply_paths_env!
          path = File.join(home, "paths.env")
          return unless File.file?(path)

          File.readlines(path).each do |line|
            key, val = line.strip.split("=", 2)
            next if key.to_s.empty? || val.nil?

            ENV[key] ||= val
          end
          @raw = @raw.merge(env_overrides)
        end

        def expand(path)
          File.expand_path(path.to_s.sub(/\A~/, Dir.home))
        end
      end
    end
  end
end
