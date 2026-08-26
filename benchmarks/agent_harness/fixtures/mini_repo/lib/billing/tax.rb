# frozen_string_literal: true
module Billing
  class Tax
    def apply(cents, rate: 0.2) = (cents * (1 + rate)).to_i
  end
end
