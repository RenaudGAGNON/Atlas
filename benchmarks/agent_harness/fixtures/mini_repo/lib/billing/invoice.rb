# frozen_string_literal: true

module Billing
  class Invoice
    attr_reader :due_on, :paid_at, :total_cents

    def initialize(due_on:, total_cents:, paid_at: nil)
      @due_on = due_on
      @total_cents = total_cents
      @paid_at = paid_at
    end

    # TARGET: agents must locate this method without scanning the whole tree blindly.
    def overdue?(as_of: Date.today)
      paid_at.nil? && due_on < as_of
    end

    def paid?
      !paid_at.nil?
    end
  end
end
