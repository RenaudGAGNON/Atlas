# frozen_string_literal: true

require "open3"
require "tmpdir"
require "fileutils"

module Atlas
  module Tools
    module Desktop
      # Linux X11 Computer Use backend (EPIC-62).
      # Screenshot: ImageMagick `import`, `scrot`, or `gnome-screenshot`.
      # Pointer/keyboard: `xdotool` when installed.
      class X11Driver
        include Atlas::Ports::DesktopDriver

        BUTTONS = { left: 1, middle: 2, right: 3 }.freeze

        def initialize(env: ENV, runner: method(:run_cmd))
          @env = env
          @runner = runner
        end

        def available?
          display? && !!(screenshot_tool || xdotool?)
        end

        def screenshot(region: nil)
          return unavailable("no DISPLAY") unless display?

          tool = screenshot_tool
          return unavailable("no screenshot tool (import/scrot/gnome-screenshot)") unless tool

          Dir.mktmpdir("atlas-desktop") do |dir|
            path = File.join(dir, "shot.png")
            ok, err = capture!(tool, path, region)
            return unavailable(err) unless ok
            return unavailable("empty screenshot") unless File.file?(path) && File.size(path).positive?

            data = File.binread(path)
            {
              ok: true,
              bytes: data.bytesize,
              mime: "image/png",
              base64: [data].pack("m0"),
              region: region,
              backend: backend
            }
          end
        end

        def click(x:, y:, button: :left)
          return unavailable("xdotool required for click") unless xdotool?

          btn = BUTTONS.fetch(button.to_sym, 1)
          status, out = @runner.call(%W[xdotool mousemove --sync #{x.to_i} #{y.to_i} click #{btn}])
          status.zero? ? { ok: true, x: x.to_i, y: y.to_i, button: button.to_s } : unavailable(out)
        end

        def type(text:)
          return unavailable("xdotool required for type") unless xdotool?

          status, out = @runner.call(%W[xdotool type --clearmodifiers --] + [text.to_s])
          status.zero? ? { ok: true, chars: text.to_s.length } : unavailable(out)
        end

        def scroll(dx: 0, dy: 0)
          return unavailable("xdotool required for scroll") unless xdotool?

          clicks = []
          dy.to_i.abs.times { clicks.concat(%W[click #{dy.to_i.negative? ? 4 : 5}]) }
          dx.to_i.abs.times { clicks.concat(%W[click #{dx.to_i.negative? ? 6 : 7}]) }
          return { ok: true, dx: dx.to_i, dy: dy.to_i } if clicks.empty?

          status, out = @runner.call(%w[xdotool] + clicks)
          status.zero? ? { ok: true, dx: dx.to_i, dy: dy.to_i } : unavailable(out)
        end

        def drag(from:, to:)
          return unavailable("xdotool required for drag") unless xdotool?

          fx, fy = Array(from).map(&:to_i)
          tx, ty = Array(to).map(&:to_i)
          status, out = @runner.call(
            %W[xdotool mousemove --sync #{fx} #{fy} mousedown 1 mousemove --sync #{tx} #{ty} mouseup 1]
          )
          status.zero? ? { ok: true, from: [fx, fy], to: [tx, ty] } : unavailable(out)
        end

        def backend
          "x11"
        end

        def capabilities
          caps = []
          caps << :screenshot if screenshot_tool
          caps.concat(%i[click type scroll drag]) if xdotool?
          caps
        end

        private

        def display?
          !@env["DISPLAY"].to_s.empty?
        end

        def xdotool?
          return @xdotool if defined?(@xdotool)

          @xdotool = command?("xdotool")
        end

        def screenshot_tool
          return @screenshot_tool if defined?(@screenshot_tool)

          @screenshot_tool = %w[import scrot gnome-screenshot].find { |c| command?(c) }
        end

        def command?(name)
          status, = @runner.call(%W[which #{name}])
          status.zero?
        rescue StandardError
          false
        end

        def capture!(tool, path, region)
          case tool
          when "import"
            argv = %w[import -window root]
            if (crop = parse_region(region))
              argv += ["-crop", "#{crop[:w]}x#{crop[:h]}+#{crop[:x]}+#{crop[:y]}"]
            end
            argv << path
            status, out = @runner.call(argv)
            [status.zero?, out]
          when "scrot"
            argv = %w[scrot]
            if (crop = parse_region(region))
              argv += ["-a", "#{crop[:x]},#{crop[:y]},#{crop[:w]},#{crop[:h]}"]
            end
            argv << path
            status, out = @runner.call(argv)
            [status.zero?, out]
          when "gnome-screenshot"
            # gnome-screenshot has no reliable crop CLI; full screen only.
            status, out = @runner.call(%W[gnome-screenshot -f #{path}])
            [status.zero?, out]
          else
            [false, "unknown tool"]
          end
        end

        def parse_region(region)
          return nil if region.nil? || region.to_s.strip.empty?

          parts = region.to_s.split(/[x,+\s]+/).map(&:to_i)
          return nil unless parts.size == 4

          { x: parts[0], y: parts[1], w: parts[2], h: parts[3] }
        end

        def unavailable(reason)
          { ok: false, reason: reason.to_s }
        end

        def run_cmd(argv)
          out, status = Open3.capture2e(*argv)
          [status.exitstatus, out.to_s.strip]
        rescue Errno::ENOENT => e
          [127, e.message]
        end
      end
    end
  end
end
