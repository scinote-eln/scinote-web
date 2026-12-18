# frozen_string_literal: true

class RepositoryUniquenessConflictsScanJob < ApplicationJob
  queue_as :default

  LOCK_NAME = 'repository_uniqueness_conflicts_scan'
  FOREGROUND_ITEMS_LIMIT = 1000

  def self.schedule(repository_id)
    return unless RepositoryBase.inventory_integrity_enabled?

    Repository.where(id: repository_id).update_all(uniqueness_scan_requested_at: Time.current)
    perform_later(repository_id)
  end

  def self.run(repository_id)
    return unless RepositoryBase.inventory_integrity_enabled?

    if RepositoryRow.active.where(repository_id: repository_id).count <= FOREGROUND_ITEMS_LIMIT
      perform_now(repository_id)
    else
      schedule(repository_id)
    end
  end

  def perform(repository_id)
    repository = Repository.find_by(id: repository_id)
    return unless repository

    with_scan_lock(repository_id) do
      started_at = Time.current
      service = RepositoryRows::UniquenessConflictsScanService.new(repository)
      conflicts = service.conflicts_by_target
      conflicting_ids = conflicts.values.flatten.uniq

      RepositoryBase.transaction do
        rows = RepositoryRow.where(repository_id: repository_id)
        rows.where(uniqueness_conflict: true).where.not(id: conflicting_ids).update_all(uniqueness_conflict: false)
        rows.where(id: conflicting_ids, uniqueness_conflict: false).update_all(uniqueness_conflict: true)
        repository.update_uniqueness_conflicts_count!(conflicting_ids.size)
        remove_resolved_targets(repository, service.scan_targets, conflicts)
      end
      Repository.where(id: repository_id)
                .where(uniqueness_scan_requested_at: ..started_at)
                .update_all(uniqueness_scan_requested_at: nil)
    end
  end

  private

  def remove_resolved_targets(repository, targets, conflicts)
    conflicts.each do |target, ids|
      repository.remove_uniqueness_scan_target!(target, case_sensitive: targets[target]) if ids.empty?
    end
  end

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
