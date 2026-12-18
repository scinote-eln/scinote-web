# frozen_string_literal: true

class RepositoryCellsController < ApplicationController
  before_action :load_repository
  before_action :load_repository_row
  before_action :load_repository_column
  before_action :check_manage_permissions

  include ApplicationHelper
  include RepositoryDatatableHelper

  def update
    value = params[:value]
    if RepositoryRows::MandatoryCellsValidator.call(repository: @repository,
                                                    cells: { @repository_column.id => value },
                                                    columns: [@repository_column]).any?
      error = I18n.t('repositories.mandatory_column.missing_value', column: @repository_column.name)
      return render json: { errors: [error] }, status: :unprocessable_content
    end

    @cell = @repository_row.repository_cells.find_by(repository_column: @repository_column)

    ActiveRecord::Base.transaction do
      if @cell.present? && value.blank?
        @repository_row.update!(last_modified_by: current_user)
        @cell.destroy!
        @cell = nil
        log_activity
      elsif @cell.blank? && value.present?
        @cell = RepositoryCell.create_with_value!(@repository_row, @repository_column, value, current_user)
        log_activity
        record_annotation_notification(@repository_row, @cell) if @cell.value_type == 'RepositoryTextValue'
      elsif @cell.present? && @cell.value.data_different?(value)
        @cell.value.update_data!(value, current_user)
        log_activity
        record_annotation_notification(@repository_row, @cell) if @cell.value_type == 'RepositoryTextValue'
      end
    end

    cell = if @cell.present?
             serialize_repository_cell_value(@cell.reload, current_team, @repository,
                                             reminders_enabled: Repository.reminders_enabled?)
           end

    response_json = { cell: cell }
    response_json[:active_reminders_count] = @repository_row.repository_cells.with_active_reminder(current_user).count if Repository.reminders_enabled?

    render json: response_json
  rescue ActiveRecord::RecordInvalid => e
    if e.record.is_a?(RepositoryTextValue) && e.record.not_unique_error?
      return render json: { errors: e.record.errors.messages_for(:data), not_unique: true },
                    status: :unprocessable_content
    end

    render json: { errors: e.record.errors.full_messages }, status: :unprocessable_content
  end

  private

  def load_repository
    @repository = Repository.readable_by_user(current_user).find_by(id: params[:repository_id])

    render_404 unless @repository
  end

  def load_repository_row
    @repository_row = @repository.repository_rows.find_by(id: params[:repository_row_id])

    render_404 unless @repository_row
  end

  def load_repository_column
    @repository_column = @repository.repository_columns.find_by(id: params[:repository_column_id])

    render_404 unless @repository_column
  end

  def check_manage_permissions
    render_403 unless can_manage_repository_rows?(@repository)
  end

  def log_activity
    Activities::CreateActivityService.call(
      activity_type: :edit_item_field_inventory,
      owner: current_user,
      subject: @repository_row,
      team: @repository.team,
      message_items: { repository_row: @repository_row.id, repository_column: @repository_column.id }
    )
  end

  def record_annotation_notification(record, cell, old_text = nil)
    smart_annotation_notification(
      old_text: old_text,
      new_text: cell.value.data,
      subject: cell.repository_row,
      title: t('notifications.repository_annotation_title',
               user: current_user.full_name,
               column: cell.repository_column.name,
               record: record.name,
               repository: record.repository.name),
      message: t('notifications.repository_annotation_message_html',
                 record: link_to(record.name, repository_url(@repository)),
                 column: link_to(cell.repository_column.name, repository_url(@repository)))
    )
  end
end
