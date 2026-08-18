# frozen_string_literal: true

module Atlas
  module Team
    class TeamRegistry
      include Atlas::Types::ResultMixin

      DEFAULT_WORKFLOWS_DIR = "examples/workflows"

      def initialize(
        config_root: nil,
        team_loader: TeamYamlLoader.new,
        role_loader: RoleYamlLoader.new
      )
        @config_root = config_root || default_config_root
        @team_loader = team_loader
        @role_loader = role_loader
        @teams = {}
        @roles = {}
      end

      def find(team_id)
        load_teams! if @teams.empty?
        team = @teams[team_id.to_s]
        return failure(Atlas::Types::NotFoundError.new("team #{team_id} not found")) unless team

        success(team)
      end

      def default_workflow(team_id)
        find(team_id).fmap(&:default_workflow)
      end

      def list_workflows(team_id)
        find(team_id).fmap(&:workflows)
      end

      def role_profile(role_name)
        load_roles! if @roles.empty?
        profile = @roles[role_name.to_s]
        return failure(Atlas::Types::NotFoundError.new("role #{role_name} not found")) unless profile

        success(profile)
      end

      def resolve_workflow_path(team_id:, workflow_ref:)
        find(team_id).bind do |team|
          workflow_id = workflow_ref.to_s
          unless team.workflow?(workflow_id)
            return failure(
              Atlas::Types::ValidationError.new("workflow #{workflow_id} not registered for team #{team_id}")
            )
          end

          path = workflow_file(workflow_id)
          return failure(Atlas::Types::NotFoundError.new("workflow file missing: #{path}")) unless File.file?(path)

          success(path)
        end
      end

      attr_reader :config_root

      private

      def default_config_root
        env = ENV.fetch("ATLAS_ROOT", nil)
        return File.expand_path(env) if env && !env.empty?

        candidate = File.expand_path("../../../../../..", __dir__)
        if File.directory?(File.join(candidate, "config/teams"))
          candidate
        else
          Dir.pwd
        end
      end

      def load_teams!
        teams_dir = File.join(@config_root, "config/teams")
        Dir.glob("#{teams_dir}/*.yml").each do |path|
          result = @team_loader.load_file(path)
          next if result.failure?

          team = result.value!
          @teams[team.id] = team
        end
      end

      def load_roles!
        roles_dir = File.join(@config_root, "config/roles")
        Dir.glob("#{roles_dir}/*.yml").each do |path|
          result = @role_loader.load_file(path)
          next if result.failure?

          profile = result.value!
          @roles[profile.role] = profile
        end
      end

      def workflow_file(workflow_id)
        File.join(@config_root, DEFAULT_WORKFLOWS_DIR, "#{workflow_id}.yml")
      end
    end
  end
end
