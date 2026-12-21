# frozen_string_literal: true
class RepositoryColumn < ApplicationRecord
  UNIQUENESS_METADATA_KEYS = %w(enforce_unique unique_case_sensitive).freeze

  belongs_to :repository, class_name: 'RepositoryBase'
  belongs_to :repository_snapshot, foreign_key: :repository_id, optional: true
  belongs_to :created_by, foreign_key: :created_by_id, class_name: 'User'
  has_many :repository_cells, dependent: :destroy
  has_many :repository_rows, through: :repository_cells, dependent: :destroy
  has_many :repository_list_items, -> { order('data ASC') }, dependent: :destroy,
                                                             index_errors: true,
                                                             inverse_of: :repository_column
  has_many :repository_status_items, -> { order('status ASC') }, dependent: :destroy,
                                                                 index_errors: true,
                                                                 inverse_of: :repository_column
  has_many :repository_checklist_items, -> { order('data ASC') }, dependent: :destroy,
                                                                  index_errors: true,
                                                                  inverse_of: :repository_column
  has_many :repository_stock_unit_items, -> { order('data ASC') }, dependent: :destroy,
                                                                  index_errors: true,
                                                                  inverse_of: :repository_column
  has_many :repository_table_filter_elements, dependent: :destroy

  accepts_nested_attributes_for :repository_status_items, allow_destroy: true
  accepts_nested_attributes_for :repository_list_items, allow_destroy: true
  accepts_nested_attributes_for :repository_checklist_items, allow_destroy: true
  accepts_nested_attributes_for :repository_stock_unit_items, allow_destroy: true

  enum :data_type, Extends::REPOSITORY_DATA_TYPES

  store_accessor :metadata, %i(reminder_value reminder_unit reminder_message enforce_unique unique_case_sensitive)

  validates :data_type, uniqueness: { if: :repository_stock_value?, scope: :repository_id }
  validates :data_type, uniqueness: { if: :repository_stock_consumption_value?, scope: :repository_id }

  validates :name,
            length: { maximum: Constants::NAME_MAX_LENGTH },
            uniqueness: { scope: :repository_id, case_sensitive: true }
  validates :name, :data_type, :repository, :created_by, presence: true
  validate :mandatory_not_allowed_for_stock, if: -> { mandatory? && will_save_change_to_mandatory? }
  validate :no_duplicate_values, if: :uniqueness_tightened?


  after_update :clear_hidden_repository_cell_reminders
  after_update :sync_unique_text_values, if: :uniqueness_settings_changed?

  before_destroy :nulify_stock_consumption
  # Single registration: Rails keeps only the last after_commit per method
  after_commit :remove_uniqueness_scan_target, on: %i(update destroy),
                                             if: -> { destroyed? || (uniqueness_settings_changed? && enforce_unique?) }

  scope :list_type, -> { where(data_type: 'RepositoryListValue') }
  scope :asset_type, -> { where(data_type: 'RepositoryAssetValue') }
  scope :status_type, -> { where(data_type: 'RepositoryStatusValue') }
  scope :checkbox_type, -> { where(data_type: 'RepositoryChecklistValue') }
  scope :stock_type, -> { where(data_type: 'RepositoryStockValue') }
  scope :stock_consumption_type, -> { where(data_type: 'RepositoryStockConsumptionValue') }

  def self.name_like(query)
    where('repository_columns.name ILIKE ?', "%#{query}%")
  end

  # Add enum check method with underscores (eg repository_list_value)
  data_types.each do |k, _|
    define_method "#{k.underscore}?" do
      public_send "#{k}?"
    end
  end

  def importable?
    if data_type == 'RepositoryStockValue'
      RepositoryBase.stock_management_enabled?
    else
      Extends::REPOSITORY_IMPORTABLE_TYPES.include?(data_type.to_sym)
    end
  end

  def deep_dup
    new_column = super

    extra_method_name = "#{data_type.underscore}_deep_dup"
    __send__(extra_method_name, new_column) if respond_to?(extra_method_name, true)

    new_column
  end

  def snapshot!(repository_snapshot)
    column_snapshot = deep_dup
    column_snapshot.assign_attributes(
      repository: repository_snapshot,
      parent_id: id,
      created_at: created_at,
      updated_at: updated_at
    )
    column_snapshot.save!
    snapshot_stock_consumption!(repository_snapshot) if repository_stock_value?
    column_snapshot
  end

  def enforce_unique=(value)
    super(ActiveModel::Type::Boolean.new.cast(value) || false)
  end

  def enforce_unique?
    enforce_unique == true
  end

  def unique_case_sensitive=(value)
    super(ActiveModel::Type::Boolean.new.cast(value) != false)
  end

  def unique_case_sensitive?
    unique_case_sensitive != false
  end

  def uniqueness_scan_target?
    repository_text_value? && repository.is_a?(Repository) && repository.uniqueness_scan_targets.key?(id.to_s)
  end

  def delimiter_char
    Constants::REPOSITORY_LIST_ITEMS_DELIMITERS_MAP[metadata['delimiter']&.to_sym] || "\n"
  end

  def items
    items_method_name = "#{data_type.chomp('Value').underscore}_items"
    items_method_name = 'repository_stock_unit_items' if data_type == 'RepositoryStockValue'
    __send__(items_method_name) if respond_to?(items_method_name, true)
  end

  private

  def uniqueness_settings_changed?
    return false unless repository_text_value? && saved_change_to_metadata?

    before, after = saved_change_to_metadata.map { |metadata| metadata.to_h.stringify_keys.slice(*UNIQUENESS_METADATA_KEYS) }
    before != after
  end

  # Enabling uniqueness or making it case insensitive can turn existing values into duplicates
  def uniqueness_tightened?
    return false if new_record? || !repository_text_value? || !enforce_unique? || !will_save_change_to_metadata?

    before = attribute_in_database(:metadata).to_h.stringify_keys
    was_enforced = before['enforce_unique'] == true
    was_case_sensitive = before['unique_case_sensitive'] != false
    !was_enforced || (was_case_sensitive && !unique_case_sensitive?)
  end

  def no_duplicate_values
    return unless repository.is_a?(Repository)
    return unless RepositoryRows::UniquenessConflictsScanService.new(repository).text_conflicts?(self)

    errors.add(:enforce_unique, :duplicates_exist)
  end

  def sync_unique_text_values
    return unless repository.is_a?(Repository)

    text_values = RepositoryTextValue.joins(:repository_cell).where(repository_cells: { repository_column_id: id })
    unless enforce_unique?
      text_values.update_all(unique_column_id: nil, unique_case_sensitive: false)
      return
    end

    # Case flag first, so values only enter the index with their final key
    text_values.update_all(unique_case_sensitive: unique_case_sensitive?)
    text_values.joins(repository_cell: :repository_row)
               .where(unique_column_id: nil, repository_rows: { archived: false })
               .update_all(unique_column_id: id)
  end

  def remove_uniqueness_scan_target
    return unless repository.is_a?(Repository) && repository.remove_uniqueness_scan_target!(id)

    RepositoryUniquenessConflictsScanJob.schedule(repository_id)
  end

  def mandatory_not_allowed_for_stock
    errors.add(:mandatory, :not_allowed_for_stock) if repository_stock_value?
  end

  def repository_list_value_deep_dup(new_column)
    repository_list_items.each do |item|
      new_column.repository_list_items << item.deep_dup
    end
  end

  def repository_checklist_value_deep_dup(new_column)
    repository_checklist_items.each do |item|
      new_column.repository_checklist_items << item.deep_dup
    end
  end

  def repository_status_value_deep_dup(new_column)
    repository_status_items.each do |item|
      new_column.repository_status_items << item.deep_dup
    end
  end

  def repository_stock_value_deep_dup(new_column)
    repository_stock_unit_items.each do |item|
      new_column.repository_stock_unit_items << item.deep_dup
    end
  end

  def snapshot_stock_consumption!(repository_snapshot)
    column_snapshot = deep_dup
    column_snapshot.assign_attributes(
      name: I18n.t('repositories.table.row_consumption'),
      repository_snapshot: repository_snapshot,
      data_type: 'RepositoryStockConsumptionValue',
      parent_id: nil
    )
    column_snapshot.save!
  end

  def clear_hidden_repository_cell_reminders
    return unless reminder_value_changed? || reminder_unit_changed?

    HiddenRepositoryCellReminder.joins(repository_cell: :repository_column)
                                .where(repository_columns: { id: id })
                                .delete_all
  end

  def nulify_stock_consumption
    if data_type == 'RepositoryStockValue'
      MyModuleRepositoryRow.where(repository_row_id: repository.repository_rows.select(:id))
                           .where.not(stock_consumption: nil)
                           .update_all(stock_consumption: nil)
    end
  end
end
