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
    Atlas::Tools::Definition.build(name, &)
  end
end
