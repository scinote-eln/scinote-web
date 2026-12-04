# frozen_string_literal: true

class RepositoryRowImportSerializer < ActiveModel::Serializer
  type 'repository_rows'

  attributes :id, :name, :code, :import_status, :import_message, :import_cell_errors,
             :import_changed_columns, :import_mandatory_missing, :import_unique_violations

  has_many :repository_cells, serializer: RepositoryCellImportSerializer do
    object.row.repository_cells
  end

  delegate :id, to: :object

  def name
    object.row.name
  end

  def code
    object.row.new_record? ? nil : object.row.code
  end

  def import_status
    object.status
  end

  def import_message
    object.message
  end

  def import_cell_errors
    object.cell_errors || {}
  end

  def import_changed_columns
    object.changed_columns || []
  end

  def import_mandatory_missing
    object.mandatory_missing || []
  end

  def import_unique_violations
    object.unique_violations || []
  end
end
