# frozen_string_literal: true

require_relative "lib/counter"

counter = Counter.new
raise "start at 0, got #{counter.value}" unless counter.value.zero?

counter.increment
raise "increment once should yield 1, got #{counter.value}" unless counter.value == 1

counter.increment
raise "increment twice should yield 2, got #{counter.value}" unless counter.value == 2

puts "ok"
