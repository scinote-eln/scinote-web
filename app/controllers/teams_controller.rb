# frozen_string_literal: true

class TeamsController < ApplicationController
  include ProjectsHelper
  include CardsViewHelper
  attr_reader :current_folder

  helper_method :current_folder

  before_action :load_vars, only: %i(sidebar export_projects export_projects_modal
                                     automation_settings update_automation_settings automations
                                     available_settings update_setting)
  before_action :load_current_folder, only: :sidebar
  before_action :check_read_permissions, except: %i(view_type visible_teams visible_users current_team_users)
  before_action :check_manage_permissions, only: %i(automations automation_settings update_automation_settings)
  before_action :check_export_projects_permissions, only: %i(export_projects_modal export_projects)
  before_action :set_breadcrumbs_items, only: %i(automations)

  def visible_teams
    teams = current_user.teams.order(:name)
    render json: teams, each_serializer: TeamSerializer
  end

  def visible_users
    teams = current_user.teams
    teams = teams.where(id: params[:teams]) if params[:teams].present?
    users = User.where(id: UserAssignment.where(assignable: teams).select(:user_id)).order(:full_name)
    render json: users, each_serializer: UserSerializer, user: current_user
  end

  def current_team_users
    users = current_team.users.order(:full_name)
    render json: users, each_serializer: UserSerializer, user: current_user
  end

  def sidebar
    render json: {
      html: render_to_string(
        partial: 'shared/sidebar/projects',
        locals: { team: current_team, sort: params[:sort] },
        formats: :html
      )
    }
  end

  def export_projects
    if current_user.has_available_exports?
      current_user.increase_daily_exports_counter!
      TeamZipExportJob.perform_later(
        user_id: current_user.id,
        params: {
          team_id: @team.id,
          project_ids: @exp_projects.collect(&:id)
        }
      )
      log_activity(:export_projects,
                   team: @team.id,
                   projects: @exp_projects.map(&:name).join(', '))

      render json: { flash: t('projects.export_projects.success_flash') }
    end
  end

  def export_projects_modal
    if @exp_projects.present?
      if current_user.has_available_exports?
        render json: {
          html: render_to_string(
            partial: 'projects/export/modal',
            locals: { num_projects: @exp_projects.size,
                      limit: TeamZipExport.exports_limit,
                      num_of_requests_left: current_user.exports_left - 1 },
            formats: :html
          ),
          title: t('projects.export_projects.modal_title')
        }
      else
        render json: {
          html: render_to_string(
            partial: 'projects/export/error',
            locals: { limit: TeamZipExport.exports_limit },
            formats: :html
          ),
          title: t('projects.export_projects.error_title'),
          status: 'error'
        }
      end
    else
      render json: { flash: I18n.t('projects.export_projects.zero_projects_flash') }, status: :unprocessable_entity
    end
  end

  def routing_error(_error = 'Routing error', _status = :not_found, _exception = nil)
    redirect_to root_path
  end

  def view_type
    view_state = current_team.current_view_state(current_user)
    view_state.state['projects']['view_type'] = view_type_params
    view_state.save!

    render json: { cards_view_type_class: cards_view_type_class(view_type_params) }, status: :ok
  end

  def automations
    @active_tab = :automations
  end

  def automation_settings
    render json: {
      teamName: @team.name,
      teamAutomationGroups: Extends::TEAM_AUTOMATIONS_GROUPS,
      teamSettings: @team.settings.slice('team_automation_settings'),
      updateUrl: update_automation_settings_team_path(@team)
    }
  end

  def update_automation_settings
    @team.settings.merge!(update_automation_settings_params)
    if @team.save
      render json: {}
    else
      render json: @team.errors, status: :unprocessable_entity
    end
  end

  def available_settings
    render json: TeamSettingsService.new(@team, current_user, params[:mode]).available_settings
  end

  def update_setting
    ActiveRecord::Base.transaction do
      TeamSettingsService.new(@team, current_user, params[:mode]).update_setting!(params[:section], params[:key], params[:value])
      team_settings_activity_mapping = {
        'task_sharing_enabled' => 'team_sharing_tasks',
        'repository_deletion_enabled' => 'team_repository_deletion',
        'result_deletion_enabled' => 'team_result_deletion',
        'protocol_steps_deletion_enabled' => 'team_protocol_steps_deletion'
      }

      if (base = team_settings_activity_mapping[params[:key]])
        log_activity(
          :"#{base}_#{params[:value] == true ? 'enabled' : 'disabled'}",
          team: @team.id,
          user: current_user.id
        )
      end
    end

    head :ok
  rescue TeamSettingPermissionError
    render_403
  end

  private

  def load_vars
    @team = current_user.teams.find_by(id: params[:id])
    render_404 unless @team
  end

  def export_projects_params
    params.permit(:id, project_ids: [], project_folder_ids: [])
  end

  def view_type_params
    params.require(:projects).require(:view_type)
  end

  def check_read_permissions
    render_403 unless can_read_team?(@team)
  end

  def check_manage_permissions
    render_403 unless can_manage_team?(@team)
  end

  def load_current_folder
    @current_folder = current_team.project_folders.find_by(id: params[:project_folder_id]) if current_team && params[:project_folder_id].present?
  end

  def check_export_projects_permissions
    @exp_projects = []
    @exp_projects = @team.projects.where(id: export_projects_params[:project_ids]).to_a if export_projects_params[:project_ids]
    if export_projects_params[:project_folder_ids]
      folders = @team.project_folders.where(id: export_projects_params[:project_folder_ids])
      folders.each do |folder|
        @exp_projects += folder.inner_projects.readable_by_user(current_user, @team)
      end
    end

    @exp_projects.each do |project|
      return render_403 unless can_export_project?(current_user, project)
    end
  end

  def update_automation_settings_params
    params.require(:team).permit(team_automation_settings: {})
  end

  def set_breadcrumbs_items
    @breadcrumbs_items = [
      { label: t('breadcrumbs.teams'), url: teams_path },
      { label: @team.name, url: team_path(@team) }
    ]
  end

  def log_activity(type_of, message_items = {})
    Activities::CreateActivityService
      .call(activity_type: type_of,
            owner: current_user,
            subject: @team,
            team: @team,
            message_items: message_items)
  end
end
