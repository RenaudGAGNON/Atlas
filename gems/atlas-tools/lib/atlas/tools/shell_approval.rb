# frozen_string_literal: true

module Atlas
  module Tools
    module ShellApproval
      class AutoApprove
        def approve?(_command:, _context: {})
          true
        end
      end

      class Callback
        def initialize(&block)
          @callback = block
        end

        def approve?(command:, context: {})
          @callback.call(command: command, context: context)
        end
      end

      class DenyAll
        def approve?(_command:, _context: {})
          false
        end
      end
    end
  end
end
