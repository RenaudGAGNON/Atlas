# frozen_string_literal: true

module Atlas
  module Tools
    module Core
      module_function

      def echo
        Definition.build(:echo) do
          description "Echo a message (debug / test)"

          params do
            required(:message).filled(:string)
          end

          execute do |message:, **_kwargs|
            Atlas::Response.text(message, details: { echoed: message })
          end
        end
      end
    end
  end
end
