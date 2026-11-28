# frozen_string_literal: true

require_relative "core/echo"
require_relative "core/grep"
require_relative "core/memory"
require_relative "core/patch_file"
require_relative "core/read_file"
require_relative "core/shell"
require_relative "core/skill"
require_relative "core/todo"
require_relative "core/write_file"
require_relative "core/desktop"
require_relative "core/decide_batch"

module Atlas
  module Tools
    module Core
      module_function

      def register_all(registry)
        registry.register("read_file", read_file)
        registry.register("write_file", write_file)
        registry.register("patch_file", patch_file)
        registry.register("grep", grep)
        registry.register("shell", shell)
        registry.register("memory", memory)
        registry.register("echo", echo)
        registry.register("todo", todo)
        registry.register("skill", skill)
        registry.register("desktop_screenshot", desktop_screenshot)
        registry.register("desktop_click", desktop_click)
        registry.register("desktop_type", desktop_type)
        registry.register("decide.batch", decide_batch)
        registry
      end
    end
  end
end
