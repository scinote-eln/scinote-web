# frozen_string_literal: true

module Api
  module V1
    module Entities
      class ExperimentsController < BaseController
        private

        def readable_records
          readable_in_teams(Experiment) do |teams|
            Experiment.joins(:project).where(projects: { team_id: teams }).readable_by_user(current_user, teams)
          end
        end

        def apply_filters(records)
          records = records.where(project_id: parse_id_list(Project, params.dig(:filter, :project_id))) if
            params.dig(:filter, :project_id).present?
          records = archived_filter(records)
          records = time_trackable_status_filter(records)
          metadata_filter(timestamps_filter(query_filter(name_filter(records)))).preload(:project)
        end

        # Experiments in archived projects are considered archived as well
        def archived_filter(records)
          case archived_param
          when true
            records.archived.or(records.where(project_id: Project.archived.select(:id)))
          when false
            records.active.where(project_id: Project.active.select(:id))
          else
            records
          end
        end

        def serializer
          ExperimentSerializer
        end
      end
    end
  end
end
