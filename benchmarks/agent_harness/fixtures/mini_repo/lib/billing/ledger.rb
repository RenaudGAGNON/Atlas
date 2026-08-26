# frozen_string_literal: true

module Billing
  class Ledger
    # Secondary target for tool-script reuse tasks.
    def balance_for(account_id:, as_of: Date.today)
      0
    end
  end
end
