# frozen_string_literal: true

module RepositoryRows
  # Creates a copy of source_row: the provided cells are created as in CreateRepositoryRowService,
  # and the source row's cells that were not provided are copied over.
  class DuplicateRepositoryRowService < CreateRepositoryRowService
    NOT_COPIED_COLUMN_TYPES = %w(RepositoryStockValue RepositoryStockConsumptionValue).freeze

    # Cells of the source row that a duplicate inherits unless the user overrides them.
    # Also used to prefill the duplicate form (NewRowFormState), so both always agree.
    def self.copyable_cells(source_row)
      source_row.repository_cells
                .joins(:repository_column)
                .where.not(repository_columns: { data_type: NOT_COPIED_COLUMN_TYPES })
    end

    def initialize(repository:, source_row:, user:, params:)
      super(repository: repository, user: user, params: params)
      @source_row = source_row
    end

    private

    # A mandatory value that was not provided counts if the source row has it, since it is copied.
    def mandatory_values_row
      @source_row
    end

    # Asset cells go last: copying them uploads files, so cheaper failures (e.g. a taken unique value)
    # should happen before any upload.
    def create_additional_cells
      asset_cells, other_cells = cells_to_copy.partition { |cell| cell.value_type == 'RepositoryAssetValue' }

      other_cells.each { |cell| copy_cell(cell) }
      asset_cells.each do |cell|
        value = copy_cell(cell)
        copied_blobs.concat(ActiveStorage::Attachment.where(record: value.asset).includes(:blob).map(&:blob))
      end
    end

    def copy_cell(cell)
      writing_cell_of(cell.repository_column) do
        RepositoryActions::DuplicateCell.new(cell, @repository_row, @user).call
      end
    end

    # Copied files are uploaded to storage immediately and a rollback does not remove them.
    def cleanup_after_rollback
      copied_blobs.each do |blob|
        blob.service.delete(blob.key)
      rescue StandardError => e
        Rails.logger.error("Failed to delete copied file #{blob.key} after rollback: #{e.message}")
      end
    end

    def log_item_activity
      Activities::CreateActivityService.call(activity_type: :copy_inventory_item,
                                             owner: @user,
                                             subject: @repository,
                                             team: @repository.team,
                                             message_items: { repository_row_new: @repository_row.id,
                                                              repository_row_original: @source_row.id })
    end

    def cells_to_copy
      self.class.copyable_cells(@source_row).preload(:repository_column).reject do |cell|
        provided_cells.key?(cell.repository_column_id.to_s)
      end
    end

    def copied_blobs
      @copied_blobs ||= []
    end
  end
end
