# frozen_string_literal: true

class Repository < RepositoryBase
  include SearchableModel
  include SearchableByNameModel
  include Assignable
  include PermissionCheckableModel
  include RepositoryImportParser
  include ArchivableModel
  include Shareable

  ID_PREFIX = 'IN'
  UNIQUENESS_SCAN_NAME_TARGET = 'name'
  include PrefixedIdModel

  belongs_to :archived_by,
             class_name: 'User',
             inverse_of: :archived_repositories,
             optional: true
  belongs_to :restored_by,
             class_name: 'User',
             inverse_of: :restored_repositories,
             optional: true
  belongs_to :repository_template, inverse_of: :repositories, optional: true
  has_many :repository_snapshots,
           class_name: 'RepositorySnapshot',
           foreign_key: :parent_id,
           inverse_of: :original_repository
  has_many :repository_ledger_records, as: :reference, dependent: :nullify
  has_many :repository_table_filters, dependent: :destroy

  before_save :sync_name_with_snapshots, if: :name_changed?
  before_destroy :refresh_report_references_on_destroy, prepend: true
  after_save :unassign_unshared_items, if: :saved_change_to_permission_level
  after_save :unlink_unshared_items, if: -> { saved_change_to_permission_level? && !globally_shared? }
  after_update :sync_unique_name_settings, if: :unique_item_names_settings_changed?
  after_commit :remove_name_scan_target, on: :update, if: -> { unique_item_names_settings_changed? && enforce_unique_item_names? }

  validates :name,
            presence: true,
            uniqueness: { scope: :team_id, case_sensitive: false },
            length: { maximum: Constants::NAME_MAX_LENGTH }
  validate :no_duplicate_item_names, if: :unique_item_names_tightened?

  scope :active, -> { where(archived: false) }
  scope :archived, -> { where(archived: true) }
  scope :globally_shared, -> { where(permission_level: %i(shared_read shared_write)) }

  scope :assigned_to_project, lambda { |project|
    joins(repository_rows: { my_module_repository_rows: { my_module: { experiment: :project } } })
      .where(repository_rows: { my_module_repository_rows: { my_module: { experiments: { project: project } } } })
  }

  scope :appendable_by_user, lambda { |user, teams = user.current_team|
    active.with_granted_permissions(user, RepositoryPermissions::ROWS_CREATE, teams)
          .where(type: Extends::REPOSITORY_APPENDABLE_TYPES)
  }

  def self.permission_class
    Repository
  end

  def top_level_assignable
    true
  end

  def has_permission_children?
    false
  end

  def self.equipment_booking_enabled?
    ApplicationSettings.instance.values['equipment_booking_enabled'] == true
  end

  def readable_by_user?(user)
    permission_granted?(user, RepositoryPermissions::READ)
  end

  def self.within_global_limits?
    return true unless Rails.configuration.x.global_repositories_limit.positive?

    count < Rails.configuration.x.global_repositories_limit
  end

  def self.within_team_limits?(team)
    return true unless Rails.configuration.x.team_repositories_limit.positive?

    team.repositories.count < Rails.configuration.x.team_repositories_limit
  end

  def self.filter_by_teams(teams = [])
    teams.blank? ? self : where(team: teams)
  end

  def permission_parent
    team
  end

  def default_sortable_columns
    [
      'assigned',
      'active_reminders_count',
      'repository_rows.id',
      'repository_rows.name',
      'relationships',
      'repository_rows.created_at',
      'users.full_name',
      'repository_rows.updated_at',
      'last_modified_by.full_name',
      'repository_rows.archived_on',
      'archived_by.full_name'
    ]
  end

  def default_search_fileds
    ['repository_rows.name', RepositoryRow::PREFIXED_ID_SQL, 'users.full_name']
  end

  def self.name_like(query)
    where('repositories.name ILIKE ?', "%#{query}%")
  end

  def importable_repository_fields
    fields = {}
    # First and foremost add record name
    fields['0'] = I18n.t('repositories.id_column')
    fields['-1'] = I18n.t('repositories.default_column')
    # Add all other custom columns
    repository_columns.order(:created_at).each do |rc|
      next unless rc.importable?

      fields[rc.id] = rc.name
    end
    fields
  end

  def copy(created_by, new_name)
    new_repo = nil

    begin
      Repository.transaction do
        # Clone the repository object
        new_repo = Repository.create!(name: new_name, team: team, created_by: created_by,
                                      enforce_unique_item_names: enforce_unique_item_names)

        # Clone columns (only if new_repo was saved)
        repository_columns.find_each do |col|
          new_col = col.deep_dup
          new_col.repository = new_repo
          new_col.created_by = created_by
          new_col.save!
        end
      end
    rescue ActiveRecord::RecordInvalid
      return false
    end

    # If everything is okay, return new_repo
    Activities::CreateActivityService
      .call(activity_type: :copy_inventory,
            owner: created_by,
            subject: new_repo,
            team: new_repo.team,
            message_items: { repository_new: new_repo.id, repository_original: id })

    new_repo
  end

  def assigned_rows(my_module)
    repository_rows.joins(:my_module_repository_rows).where(my_module_repository_rows: { my_module_id: my_module.id })
  end

  def unassign_unshared_items
    return if shared_read? || shared_write?

    MyModuleRepositoryRow.joins(my_module: { experiment: { project: :team } })
                         .joins(repository_row: :repository)
                         .where(repository_rows: { repository: self })
                         .where.not(my_module: { experiment: { projects: { team: team } } })
                         .where.not(my_module: { experiment: { projects: { team: teams_shared_with } } })
                         .destroy_all
  end

  def unlink_unshared_items
    repository_rows_ids = repository_rows.select(:id)
    rows_to_unlink = RepositoryRow.joins("LEFT JOIN repository_row_connections \
                                         ON repository_rows.id = repository_row_connections.parent_id \
                                         OR repository_rows.id = repository_row_connections.child_id")
                                  .where("repository_row_connections.parent_id IN (?) \
                                         OR repository_row_connections.child_id IN (?)",
                                         repository_rows_ids,
                                         repository_rows_ids)
                                  .joins(:repository)
                                  .where.not(repository: self)
                                  .where.not(repositories: { team: team })
                                  .distinct

    RepositoryRowConnection.where(parent: repository_rows_ids, child: rows_to_unlink)
                           .destroy_all
    RepositoryRowConnection.where(child: repository_rows_ids, parent: rows_to_unlink)
                           .destroy_all
  end

  def archived_branch?
    archived?
  end

  def scan_for_duplicates!(target, case_sensitive)
    return unless RepositoryBase.inventory_integrity_enabled?

    Repository.where(id: id).update_all(
      ['uniqueness_scan_targets = uniqueness_scan_targets || jsonb_build_object(?::text, ?::boolean), ' \
       'uniqueness_banner_dismissed = FALSE',
       target.to_s, case_sensitive ? true : false]
    )
    RepositoryUniquenessConflictsScanJob.run(id)
  end

  def update_uniqueness_conflicts_count!(count)
    update_column(:uniqueness_conflicts_count, count)
    broadcast_duplicates_banner
  end

  def dismiss_duplicates_banner!
    update_column(:uniqueness_banner_dismissed, true)
    broadcast_duplicates_banner
  end

  def broadcast_duplicates_banner
    count, dismissed = Repository.where(id: id).pick(:uniqueness_conflicts_count, :uniqueness_banner_dismissed)
    RepositoryDuplicatesChannel.broadcast_to(self, count: count, dismissed: dismissed)
  end

  def duplicates_scan_status
    requested_at, count = Repository.where(id: id).pick(:uniqueness_scan_requested_at, :uniqueness_conflicts_count)
    { in_progress: requested_at.present?, count: count.to_i }
  end

  # With case_sensitive, removes only if unchanged, so a concurrent new request is kept
  def remove_uniqueness_scan_target!(target, case_sensitive: nil)
    scope = Repository.where(id: id)
    scope = if case_sensitive.nil?
              scope.where('uniqueness_scan_targets -> ?::text IS NOT NULL', target.to_s)
            else
              scope.where('uniqueness_scan_targets -> ?::text = to_jsonb(?::boolean)', target.to_s, case_sensitive)
            end
    scope.update_all(['uniqueness_scan_targets = uniqueness_scan_targets - ?::text', target.to_s]).positive?
  end

  private

  def unique_item_names_settings_changed?
    saved_change_to_enforce_unique_item_names? || saved_change_to_unique_item_names_case_sensitive?
  end

  # Enabling uniqueness or making it case insensitive can turn existing names into duplicates
  def unique_item_names_tightened?
    return false if new_record? || !enforce_unique_item_names?

    will_save_change_to_enforce_unique_item_names? ||
      (will_save_change_to_unique_item_names_case_sensitive? && !unique_item_names_case_sensitive?)
  end

  def no_duplicate_item_names
    return unless RepositoryRows::UniquenessConflictsScanService.new(self).name_conflicts?

    errors.add(:enforce_unique_item_names, :duplicates_exist)
  end

  def sync_unique_name_settings
    repository_rows.update_all(enforce_unique_name: enforce_unique_item_names?,
                               unique_name_case_sensitive: enforce_unique_item_names? && unique_item_names_case_sensitive?)
  end

  def remove_name_scan_target
    RepositoryUniquenessConflictsScanJob.schedule(id) if remove_uniqueness_scan_target!(UNIQUENESS_SCAN_NAME_TARGET)
  end

  def sync_name_with_snapshots
    repository_snapshots.update(name: name)
  end

  def refresh_report_references_on_destroy
    report_elements.find_each do |report_element|
      repository_snapshot = report_element.my_module
                                          .repository_snapshots
                                          .where(original_repository: self)
                                          .order(:selected, created_at: :desc)
                                          .first
      report_element.update(repository: repository_snapshot) if repository_snapshot
    end
  end
end
