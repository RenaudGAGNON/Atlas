# frozen_string_literal: true

require_relative "lib/calc"

failures = []
failures << "add" unless Calc.add(2, 3) == 5
failures << "subtract" unless Calc.subtract(9, 4) == 5
failures << "multiply" unless Calc.multiply(3, 4) == 12
failures << "divide" unless Calc.divide(10, 4) == 2.5
begin
  Calc.divide(1, 0)
  failures << "zero_should_raise"
rescue ZeroDivisionError
  # ok
end

if failures.empty?
  puts "OK"
  exit 0
else
  warn "FAIL: #{failures.join(', ')}"
  exit 1
end
