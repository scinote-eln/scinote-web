# frozen_string_literal: true

class RepositoryTextValue < ApplicationRecord
  include SearchableModel

  belongs_to :created_by, foreign_key: :created_by_id,
                          class_name: 'User',
                          inverse_of: :created_repository_text_values
  belongs_to :last_modified_by, foreign_key: :last_modified_by_id,
                                class_name: 'User',
                                inverse_of: :modified_repository_text_values
  has_one :repository_cell, as: :value, dependent: :destroy, touch: true
  accepts_nested_attributes_for :repository_cell

  before_create :copy_unique_settings
  before_save -> { self.has_smart_annotation = data.match?(SmartAnnotations::TagToHtml::ALL_REGEX) }, if: -> { data_changed? }

  validates :repository_cell, presence: true
  validates :data, presence: true, length: { maximum: Constants::TEXT_MAX_LENGTH }
  validate :data_unique_in_column, if: -> { new_record? || will_save_change_to_data? }
  before_update :remember_duplicates, if: :will_save_change_to_data?
  before_destroy :remember_duplicates, prepend: true
  after_commit :refresh_duplicate_flag, on: %i(update destroy)

  SORTABLE_COLUMN_NAME = 'repository_text_values.data'
  # Must match the expression of index_repository_text_values_on_unique_data
  UNIQUE_DATA_KEY_SQL = 'MD5(CASE WHEN repository_text_values.unique_case_sensitive THEN repository_text_values.data ' \
                        'ELSE LOWER(repository_text_values.data) END)'

  def formatted
    data
  end

  def self.add_filter_condition(repository_rows, join_alias, filter_element)
    case filter_element.operator
    when 'contains'
      repository_rows
        .where("#{join_alias}.data ILIKE ?", "%#{sanitize_sql_like(filter_element.parameters['text'])}%")
    when 'doesnt_contain'
      repository_rows
        .where.not("#{join_alias}.data ILIKE ?", "%#{sanitize_sql_like(filter_element.parameters['text'])}%")
    else
      raise ArgumentError, 'Wrong operator for RepositoryTextValue!'
    end
  end

  def data_different?(new_data)
    new_data != data
  end

  def update_data!(new_data, user, preview: false)
    self.data = new_data
    self.last_modified_by = user
    preview ? validate : save!
  end

  def snapshot!(cell_snapshot)
    value_snapshot = dup
    value_snapshot.assign_attributes(
      repository_cell: cell_snapshot,
      created_at: created_at,
      updated_at: updated_at
    )
    value_snapshot.save!
  end

  def self.new_with_payload(payload, attributes)
    value = new(attributes)
    value.data = payload
    value
  end

  def self.import_from_text(text, attributes, _options = {})
    return nil if text.blank?

    new(attributes.merge(data: text))
  end

  alias export_formatted formatted

  def not_unique_error?
    errors.of_kind?(:data, :not_unique)
  end

  private

  def remember_duplicates
    @cell_column = repository_cell&.repository_column
    @cell_row = repository_cell&.repository_row
    @former_duplicate_ids = @cell_column&.enforce_unique? && @cell_row ? @cell_row.current_duplicate_ids : []
  end

  def refresh_duplicate_flag
    return unless destroyed? || saved_change_to_data?
    return unless @cell_column&.enforce_unique? && @cell_row&.duplicated?

    RepositoryRow.find_by(id: @cell_row.id)&.refresh_duplicate_flag!(@former_duplicate_ids.to_a)
  end

  def unique_column
    column = repository_cell.repository_column
    column if column.enforce_unique? && column.repository.is_a?(Repository)
  end

  def copy_unique_settings
    column = unique_column
    self.unique_column_id = column && !repository_cell.repository_row.row_archived? ? column.id : nil
    self.unique_case_sensitive = column.present? && column.unique_case_sensitive?
  end

  def data_unique_in_column
    return unless RepositoryBase.inventory_integrity_enabled?
    return if data.blank?
    # Missing cell, column or row is reported by the presence validations
    return if repository_cell&.repository_column.nil? || repository_cell.repository_row.nil?

    column = unique_column
    return unless column
    return if repository_cell.repository_row.row_archived?

    value_key = column.unique_case_sensitive? ? 'MD5(?)' : 'MD5(LOWER(?))'
    duplicates = RepositoryTextValue.where(unique_column_id: column.id)
                                    .where("#{UNIQUE_DATA_KEY_SQL} = #{value_key}", data.strip)
    duplicates = duplicates.where.not(id: id) if persisted?

    errors.add(:data, :not_unique) if duplicates.exists?
  end
end
