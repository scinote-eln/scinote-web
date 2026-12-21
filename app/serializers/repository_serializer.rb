# frozen_string_literal: true

class RepositorySerializer < ActiveModel::Serializer
  include Rails.application.routes.url_helpers

  attributes :urls, :id, :team_id, :repository_columns, :name, :export_actions, :team_name, :has_active_reminders,
             :enforce_table_state, :default_table_state, :enforce_unique_item_names,
             :unique_item_names_case_sensitive

  def repository_columns
    object.repository_columns.pluck(:id, :name, :data_type, :mandatory)
  end

  def enforce_table_state
    RepositoryBase.inventory_integrity_enabled? && object.enforce_table_state
  end

  def has_active_reminders
    object.has_reminders? && object.repository_rows.with_active_reminders(object, current_user).any?
  end

  def team_name
    object.team.name
  end

  def export_actions
    {
      path: export_repositories_team_repositories_path(object.team),
      export_file_type: current_user.repository_export_file_type || 'xlsx'
    }
  end

  def urls
    {
      parse_sheet: parse_sheet_repository_path(object),
      import_records: import_records_repository_path(object),
      export_empty_repository: export_empty_repository_team_repository_path(object.team, object)
    }
  end
end
