# frozen_string_literal: true

# Intentional bug for the debug_failing_spec bench: increment is off by one.
class Counter
  attr_reader :value

  def initialize
    @value = 0
  end

  def increment
    @value += 2
  end
end
