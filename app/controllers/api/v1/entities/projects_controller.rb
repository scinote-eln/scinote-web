# frozen_string_literal: true

module Api
  module V1
    module Entities
      class ProjectsController < BaseController
        private

        def readable_records
          # Unlike the regular API, team owners only get projects they can read, so that every
          # returned project can be opened, along with its experiments and tasks
          readable_in_teams(Project) { |teams| Project.where(team: teams).readable_by_user(current_user, teams) }
        end

        def apply_filters(records)
          records = records.where(project_folder_id: parse_id_list(ProjectFolder, params.dig(:filter, :project_folder_id))) if
            params.dig(:filter, :project_folder_id).present?
          records = archived_filter(records)
          records = time_trackable_status_filter(records)
          metadata_filter(timestamps_filter(query_filter(name_filter(records))))
            .preload(:team_assignments, :project_comments)
        end

        def serializer
          ProjectSerializer
        end

        def permitted_includes
          %w(comments supervised_by)
        end
      end
    end
  end
end
