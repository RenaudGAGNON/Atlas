# Broken calculator — agent must fix so ruby test_calc.rb exits 0
# Bug: divide returns a*b instead of float a/b
module Calc
  module_function

  def add(a, b)
    a + b
  end

  def subtract(a, b)
    a - b
  end

  def multiply(a, b)
    a * b
  end

  def divide(a, b)
    raise ZeroDivisionError, "division by zero" if b.zero?

    a * b # BUG: should be a.to_f / b
  end
end
