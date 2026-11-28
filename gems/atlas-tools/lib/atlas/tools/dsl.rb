# frozen_string_literal: true

module Atlas
  module Tools
    class DSL
      class << self
        def define(name, &)
          Definition.build(name, &)
        end
      end
    end
  end
end

module Atlas
  def self.tool(name, &)
    definition = Atlas::Tools::Definition.build(name, &)
    if defined?(Atlas::Tools::ToolPackLoader)
      Atlas::Tools::ToolPackLoader.capture_definition!(definition)
    end
    definition
  end
end
