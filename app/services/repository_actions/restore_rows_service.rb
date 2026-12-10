# frozen_string_literal: true

module RepositoryActions
  class RestoreRowsService < ArchiveRowsBaseService
    def call
      return self unless valid? && unique_values_kept?

      ActiveRecord::Base.transaction do
        @repository_rows.find_each(batch_size: 100) do |row|
          row.restore!(@user)
          log_activity(:restore_inventory_item, row) if @log_activities
        end
      rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
        @errors[:restoring_error] = I18n.t('repositories.restore_records.unsuccess_flash', repository: @repository.name)
        raise ActiveRecord::Rollback
      end

      self
    end

    private

    def unique_values_kept?
      return true unless RepositoryBase.inventory_integrity_enabled?

      conflicts = RepositoryRows::UniquenessConflictsScanService.new(@repository).restore_conflicts(@repository_rows)
      if conflicts[:name]
        @errors[:uniqueness_error] = I18n.t('repositories.restore_records.name_not_unique')
      elsif conflicts[:columns].any?
        column_names = conflicts[:columns].map(&:name).join(', ')
        @errors[:uniqueness_error] = I18n.t('repositories.restore_records.columns_not_unique', columns: column_names)
      end

      succeed?
    end

    def scoped_repository_rows(ids)
      @repository.repository_rows.where(id: ids).archived
    end
  end
end
