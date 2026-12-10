# frozen_string_literal: true

class RepositoryUniquenessConflictsScanJob < ApplicationJob
  queue_as :default

  LOCK_NAME = 'repository_uniqueness_conflicts_scan'

  def self.schedule(repository_id)
    return unless RepositoryBase.inventory_integrity_enabled?

    perform_later(repository_id)
  end

  def perform(repository_id)
    repository = Repository.find_by(id: repository_id)
    return unless repository

    with_scan_lock(repository_id) do
      conflicting_ids = RepositoryRows::UniquenessConflictsScanService.new(repository).call

      RepositoryBase.transaction do
        rows = RepositoryRow.where(repository_id: repository_id)
        rows.where(uniqueness_conflict: true).where.not(id: conflicting_ids).update_all(uniqueness_conflict: false)
        rows.where(id: conflicting_ids, uniqueness_conflict: false).update_all(uniqueness_conflict: true)
        repository.update_column(:uniqueness_conflicts_count, conflicting_ids.size)
      end
    end
  end

  private

  def with_scan_lock(repository_id)
    connection = ActiveRecord::Base.connection
    connection.select_value(lock_sql('pg_advisory_lock', repository_id))
    yield
  ensure
    connection&.select_value(lock_sql('pg_advisory_unlock', repository_id))
  end

  def lock_sql(function, repository_id)
    ActiveRecord::Base.sanitize_sql_array(["SELECT #{function}(hashtext(?), ?)", LOCK_NAME, repository_id.to_i])
  end
end
