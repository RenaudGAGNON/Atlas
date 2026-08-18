# frozen_string_literal: true

module Atlas
  module Team
    class TeamDefinition
      attr_reader :id, :description, :default_workflow, :roles, :workflows, :success_metrics,
                  :role_profiles_dir

      def initialize(
        id:,
        description: nil,
        default_workflow: nil,
        roles: [],
        workflows: [],
        success_metrics: [],
        role_profiles_dir: nil
      )
        @id = id.to_s
        @description = description.to_s
        @default_workflow = default_workflow&.to_s
        @roles = Array(roles).map(&:to_s)
        @workflows = Array(workflows).map(&:to_s)
        @success_metrics = Array(success_metrics).map(&:to_s)
        @role_profiles_dir = role_profiles_dir
      end

      def workflow?(workflow_id)
        workflows.include?(workflow_id.to_s)
      end
    end
  end
end
