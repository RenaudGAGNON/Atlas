# frozen_string_literal: true

module Atlas
  module Supervisor
    class OfferSwarmStep
      def initialize(db)
        @offer = Atlas::Swarm::OfferStep.new(db)
      end

      def call(mission_id:, step_id:, role:, depends_on: [], payload: {})
        @offer.call(
          mission_id: mission_id,
          step_id: step_id,
          role: role,
          depends_on: depends_on,
          payload: payload
        )
      end
    end
  end
end
