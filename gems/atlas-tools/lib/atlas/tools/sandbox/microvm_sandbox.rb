# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "securerandom"
require "tmpdir"

module Atlas
  module Tools
    module Sandbox
      # Real Firecracker microVM backend (EPIC-54). Never falls back to host shell.
      class MicrovmSandbox
        include Atlas::Ports::SandboxRunner

        FORBIDDEN = %w[/var/run/docker.sock /run/docker.sock].freeze

        def initialize(config: nil)
          @config = config || FirecrackerConfig.load
        end

        def available?
          @config.ready?
        end

        def isolation_kind
          "microvm"
        end

        def missing
          @config.missing_requirements
        end

        def exec(command:, cwd:, env: {}, network_env: {})
          unless available?
            return Result.denied("microvm unavailable: #{missing.join(', ')}")
          end

          workspace = File.expand_path(cwd.to_s)
          if FORBIDDEN.any? { |p| workspace == p || workspace.start_with?("#{p}/") }
            return Result.denied("forbidden workspace path for microvm")
          end

          # Guest has no network interface unless ATLAS_FC_NET=1 (tap) is configured separately.
          _ = network_env

          Dir.mktmpdir("atlas-fc-") do |tmpdir|
            run_in_microvm(tmpdir, command: command, workspace: workspace, env: stringify(env))
          end
        rescue StandardError => e
          Result.denied("microvm error: #{e.class}: #{e.message}")
        end

        def spawn_session(workspace:, profile: nil)
          return nil unless available?

          { id: SecureRandom.hex(8), workspace: workspace.to_s, profile: profile, backend: "microvm" }
        end

        def teardown(_session_id = nil)
          true
        end

        private

        def run_in_microvm(tmpdir, command:, workspace:, env:)
          work_img = File.join(tmpdir, "workspace.ext4")
          root_copy = File.join(tmpdir, "rootfs.ext4")
          FileUtils.cp(@config.rootfs, root_copy)

          build_workspace_image!(work_img, workspace: workspace, command: command, env: env)

          config_path = File.join(tmpdir, "vm_config.json")
          log_path = File.join(tmpdir, "firecracker.log")
          File.write(config_path, JSON.pretty_generate(vm_config(root_copy, work_img, log_path)))

          api_sock = File.join(tmpdir, "firecracker.sock")
          cmd = [
            @config.firecracker_bin,
            "--api-sock", api_sock,
            "--config-file", config_path
          ]

          stdout_log = File.join(tmpdir, "fc.stdout")
          stderr_log = File.join(tmpdir, "fc.stderr")
          pid = spawn(*cmd, out: stdout_log, err: stderr_log)
          status = wait_pid(pid, @config.exec_timeout_seconds)
          unless status
            begin
              Process.kill("KILL", pid)
            rescue StandardError
              nil
            end
            Process.wait(pid) rescue nil
            return Result.denied("microvm timed out after #{@config.exec_timeout_seconds}s")
          end

          extract_result(work_img, fc_status: status.exitstatus, stdout_log: stdout_log, stderr_log: stderr_log, log_path: log_path)
        end

        def vm_config(rootfs, workspace_img, log_path)
          {
            "boot-source" => {
              "kernel_image_path" => @config.kernel,
              "boot_args" => @config.boot_args
            },
            "drives" => [
              {
                "drive_id" => "rootfs",
                "path_on_host" => rootfs,
                "is_root_device" => true,
                "is_read_only" => false
              },
              {
                "drive_id" => "workspace",
                "path_on_host" => workspace_img,
                "is_root_device" => false,
                "is_read_only" => false
              }
            ],
            "machine-config" => {
              "vcpu_count" => @config.vcpus,
              "mem_size_mib" => @config.mem_size_mib,
              "smt" => false
            },
            "logger" => {
              "log_path" => log_path,
              "level" => "Info",
              "show_level" => true,
              "show_log_origin" => false
            }
          }
        end

        def build_workspace_image!(image_path, workspace:, command:, env:)
          stage = Dir.mktmpdir("atlas-fc-ws-")
          begin
            # Mirror workspace files (best-effort; skip huge/irrelevant trees)
            copy_workspace(workspace, stage)
            env_exports = env.map { |k, v| "export #{shell_escape(k)}=#{shell_escape(v)}" }.join("\n")
            File.write(File.join(stage, ".atlas-cmd.sh"), <<~SH)
              #!/bin/sh
              set -e
              #{env_exports}
              cd /workspace
              #{command}
            SH
            FileUtils.chmod(0o755, File.join(stage, ".atlas-cmd.sh"))

            size_mb = [@config.workspace_size_mb, 64].max
            system("truncate", "-s", "#{size_mb}M", image_path) or raise "truncate failed"
            out, err, st = Open3.capture3(mke2fs_bin, "-t", "ext4", "-d", stage, "-F", image_path)
            raise "mke2fs failed: #{err}" unless st.success?
          ensure
            FileUtils.remove_entry(stage) if stage && File.directory?(stage)
          end
        end

        def copy_workspace(src, dest)
          # Copy contents into image root so guest mounts see files at /workspace/*
          Dir.children(src).each do |entry|
            next if entry.start_with?(".atlas-")

            s = File.join(src, entry)
            d = File.join(dest, entry)
            FileUtils.cp_r(s, d)
          rescue StandardError
            next
          end
        end

        def extract_result(work_img, fc_status:, stdout_log:, stderr_log:, log_path:)
          stage = Dir.mktmpdir("atlas-fc-out-")
          begin
            # debugfs can dump files without root
            dump = lambda do |guest_path, host_path|
              Open3.capture3("debugfs", "-R", "dump #{guest_path} #{host_path}", work_img)
            end
            stdout_path = File.join(stage, "stdout")
            stderr_path = File.join(stage, "stderr")
            exit_path = File.join(stage, "exit")
            dump.call("/.atlas-stdout", stdout_path)
            dump.call("/.atlas-stderr", stderr_path)
            dump.call("/.atlas-exit", exit_path)

            guest_out = File.file?(stdout_path) ? File.read(stdout_path) : ""
            guest_err = File.file?(stderr_path) ? File.read(stderr_path) : ""
            guest_exit = File.file?(exit_path) ? File.read(exit_path).to_i : nil

            if guest_exit.nil?
              fc_out = File.file?(stdout_log) ? File.read(stdout_log) : ""
              fc_err = File.file?(stderr_log) ? File.read(stderr_log) : ""
              fc_log = File.file?(log_path) ? File.read(log_path) : ""
              return Result.denied(
                "microvm produced no guest result (fc_exit=#{fc_status}): #{fc_err}\n#{fc_log}\n#{fc_out}"
              )
            end

            Result.ok(stdout: guest_out, stderr: guest_err, exit_status: guest_exit)
          ensure
            FileUtils.remove_entry(stage) if stage && File.directory?(stage)
          end
        end

        def wait_pid(pid, timeout)
          deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout
          loop do
            result = Process.wait2(pid, Process::WNOHANG)
            return result[1] if result

            return nil if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

            sleep 0.05
          end
        end

        def shell_escape(value)
          "'#{value.to_s.gsub("'", "'\\\\''")}'"
        end

        def mke2fs_bin
          return "mke2fs" if system("command", "-v", "mke2fs", out: File::NULL, err: File::NULL)

          %w[/usr/sbin/mke2fs /sbin/mke2fs].find { |p| File.executable?(p) } || "mke2fs"
        end

        def stringify(hash)
          hash.to_h.transform_keys(&:to_s).transform_values(&:to_s)
        end
      end
    end
  end
end
