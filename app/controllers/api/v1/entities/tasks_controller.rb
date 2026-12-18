# frozen_string_literal: true

module Api
  module V1
    module Entities
      class TasksController < BaseController
        private

        def readable_records
          readable_in_teams(MyModule) do |teams|
            # Narrowing down to tasks of readable experiments first keeps the permission scope fast,
            # tasks of unreadable experiments are not accessible in the regular API either
            readable_experiments = Experiment.joins(:project)
                                             .where(projects: { team_id: teams })
                                             .readable_by_user(current_user, teams)
            MyModule.where(experiment_id: readable_experiments.select(:id)).readable_by_user(current_user, teams)
          end
        end

        def apply_filters(records)
          records = records.where(experiment_id: parse_id_list(Experiment, params.dig(:filter, :experiment_id))) if
            params.dig(:filter, :experiment_id).present?
          if params.dig(:filter, :project_id).present?
            records = records.where(
              experiment_id: Experiment.where(project_id: parse_id_list(Project, params.dig(:filter, :project_id)))
                                       .select(:id)
            )
          end
          records = archived_filter(records)
          records = status_filter(records)
          records = designated_users_filter(records)
          metadata_filter(timestamps_filter(query_filter(name_filter(records))))
            .preload(:my_modules, :my_module_antecessors, :task_comments,
                     my_module_status: %i(previous_status next_status), experiment: :project)
        end

        # Tasks in archived experiments or projects are considered archived as well
        def archived_filter(records)
          case archived_param
          when true
            records.archived.or(records.where(experiment_id: Experiment.is_archived(true).select(:id)))
          when false
            records.active.where(experiment_id: Experiment.is_archived(false).select(:id))
          else
            records
          end
        end

        # filter[status_id]=1,2 and/or filter[status_name]=progress (ILIKE)
        def status_filter(records)
          status_ids = params.dig(:filter, :status_id)
          records = records.where(my_module_status_id: parse_id_list(MyModuleStatus, status_ids)) if status_ids.present?
          if params.dig(:filter, :status_name).present?
            records = records.where(
              my_module_status_id: MyModuleStatus.where(
                'my_module_statuses.name ILIKE ?',
                "%#{MyModuleStatus.sanitize_sql_like(params.dig(:filter, :status_name).to_s)}%"
              ).select(:id)
            )
          end
          records
        end

        # filter[designated_users]=me or filter[designated_users]=1,2
        def designated_users_filter(records)
          return records if params.dig(:filter, :designated_users).blank?

          user_ids = params.dig(:filter, :designated_users).to_s.split(',').map(&:strip).map do |id|
            next current_user.id if id == 'me'

            parse_prefixed_id(User, id) || raise(FilterParamError)
          end

          records.where(id: UserMyModule.where(user_id: user_ids).select(:my_module_id))
        end

        def serializer
          TaskSerializer
        end

        def permitted_includes
          %w(comments)
        end
      end
    end
  end
end
