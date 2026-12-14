# frozen_string_literal: true

class SmartAnnotationsController < ApplicationController
  include InputSanitizeHelper
  include ActionView::Helpers::TextHelper
  include ApplicationHelper

  before_action :load_sa_tag
  before_action :load_resource

  def show
    if params[:data]
      return render json: deleted_resource_data if resource_deleted?

      readable = resource_readable?
      render json: {
        name: readable && resource_name,
        type: resource_tag,
        archived: readable && resource_archived?,
        deleted: false
      }.merge(file_data)
    else
      redirect_to redirect_path
    end
  end

  def user
    user_team_assignment = @resource.user_assignments.find_by(assignable: current_team)
    render json: {
      name: @resource.name,
      email: @resource.email,
      avatar_url: user_avatar_absolute_url(@resource, :thumb),
      info: I18n.t(
        'atwho.users.popover_html',
        role: user_team_assignment ? user_team_assignment.user_role.name.capitalize : '/',
        team: user_team_assignment ? user_team_assignment.assignable.name : I18n.t('atwho.users.not_in_this_team'),
        time: user_team_assignment ? I18n.l(user_team_assignment.created_at, format: :full_date) : '/'
      )
    }
  end

  private

  def load_sa_tag
    @sa_tag = params.require(:tag)[1..].split('~')[1]
    render_404 if @sa_tag.blank?
  end

  def load_resource
    @resource =
      if params[:tag][0] == '@'
        User.mentionable_in(current_team).find_by(id: @sa_tag.base62_decode)
      else
        resource_id = params[:tag][1..].split('~')[2]&.base62_decode
        resource_class =
          case @sa_tag
          when 'prj'
            Project
          when 'exp'
            Experiment
          when 'tsk'
            MyModule
          when 'rep_item'
            RepositoryRow
          when 'rep'
            Repository
          when 'file'
            Asset
          end
        return render_404 unless resource_class && resource_id

        resource_class.find_by(id: resource_id)
      end

    if @resource.blank? && action_name == 'user' && Rails.configuration.x.disable_out_of_team_mentions
      return render json: { hidden: true }, status: :not_found
    end

    render_404 if @resource.blank? && !(action_name == 'show' && params[:data])
  end

  def resource_deleted?
    @resource.blank? || (@resource.is_a?(RepositoryRow) && @resource.repository.blank?)
  end

  def deleted_resource_data
    {
      name: params[:tag][1..].split('~')[0].presence,
      type: deleted_resource_tag,
      archived: false,
      deleted: true
    }
  end

  def deleted_resource_tag
    case @sa_tag
    when 'rep_item', 'rep'
      'Inv'
    when 'file'
      :Fl
    else
      @sa_tag
    end
  end

  def resource_archived?
    if @resource.is_a?(Asset)
      @resource.archived? || @resource.my_module&.archived_branch? || false
    else
      @resource.archived_branch?
    end
  end

  def resource_name
    case @resource
    when Asset
      @resource.file_title.presence || @resource.file_name
    else
      @resource.name
    end
  end

  def resource_tag
    case @resource
    when RepositoryRow
      repository_acronym(@resource.repository)
    when Repository
      :INV
    when Asset
      :Fl
    else
      @sa_tag
    end
  end

  def resource_readable?
    case @resource
    when RepositoryRow
      @resource.repository.readable_by_user?(current_user)
    when Asset
      @resource.my_module.present? && can_read_my_module?(current_user, @resource.my_module)
    else
      @resource.readable_by_user?(current_user)
    end
  end

  def redirect_path
    case @resource
    when Project
      experiments_path(project_id: @resource.id)
    when Experiment
      my_modules_experiment_path(@resource)
    when MyModule
      protocols_my_module_path(@resource)
    when RepositoryRow
      repository_repository_row_path(@resource.repository, @resource, my_module_id: params[:my_module_id])
    when Repository
      repository_path(@resource)
    when Asset
      rails_blob_path(@resource.file, disposition: 'attachment')
    end
  end

  def file_data
    return {} unless @resource.is_a?(Asset) && resource_readable?

    {
      id: @resource.id,
      url: rails_blob_path(@resource.file, disposition: 'attachment'),
      preview_url: asset_file_preview_path(@resource, preview: true),
      page: params[:tag][1..].split('~')[3]
    }
  end

  def repository_acronym(repository)
    words = repository.name.strip.split
    case words.size
    when 1 then words[0][0..2]
    when 2 then words[0][0..1] + words[1][0]
    else words[0..2].map(&:chr).join
    end.capitalize
  end
end
