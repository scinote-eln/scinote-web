# frozen_string_literal: true

class Team < ApplicationRecord
  include SearchableModel
  include ViewableModel
  include Assignable
  include PermissionCheckableModel
  include TinyMceImages

  # Not really MVC-compliant, but we just use it for logger
  # output in space_taken related functions
  include ActionView::Helpers::NumberHelper

  before_save -> { shareable_links.destroy_all }, if: -> { !shareable_links_enabled? }
  before_create :init_default_settings
  after_create :generate_template_project
  after_create :create_default_label_templates
  after_create :create_default_repository_templates

  scope :teams_select, -> { select(:id, :name).order(name: :asc) }
  scope :ordered, -> { order('LOWER(name)') }

  auto_strip_attributes :name, :description, nullify: false
  validates :name,
            length: { minimum: Constants::NAME_MIN_LENGTH,
                      maximum: Constants::NAME_MAX_LENGTH }
  validates :description, length: { maximum: Constants::TEXT_MAX_LENGTH }

  belongs_to :created_by, class_name: 'User', optional: true
  belongs_to :last_modified_by, class_name: 'User', optional: true
  has_many :user_groups, dependent: :destroy
  has_many :projects, inverse_of: :team, dependent: :destroy
  has_many :project_folders, inverse_of: :team, dependent: :destroy
  has_many :protocols, inverse_of: :team, dependent: :destroy
  has_many :repository_protocols,
           (lambda do
             where(protocol_type: %i(in_repository_published_original
                                     in_repository_draft
                                     in_repository_published_version))
           end),
           class_name: 'Protocol',
           dependent: :destroy
  has_many :protocol_keywords, inverse_of: :team, dependent: :destroy
  has_many :tiny_mce_assets, inverse_of: :team, dependent: :destroy
  has_many :repositories, dependent: :destroy
  has_many :reports, inverse_of: :team, dependent: :destroy
  has_many :activities, inverse_of: :team, dependent: :destroy
  has_many :assets, inverse_of: :team, dependent: :destroy
  has_many :label_templates, dependent: :destroy
  has_many :repository_templates, inverse_of: :team, dependent: :destroy
  has_many :team_shared_objects, inverse_of: :team, dependent: :destroy
  has_many :team_shared_repositories,
           -> { where(shared_object_type: 'RepositoryBase') },
           class_name: 'TeamSharedObject',
           inverse_of: :team,
           dependent: :destroy
  has_many :shared_repositories,
           through: :team_shared_objects,
           source: :shared_object,
           source_type: 'RepositoryBase',
           dependent: :destroy
  has_many :shareable_links, inverse_of: :team, dependent: :destroy
  has_many :storage_locations, dependent: :destroy
  has_many :forms, dependent: :destroy
  has_many :team_assignments, dependent: :destroy
  has_many :tags, dependent: :destroy
  has_many :calendar_events, dependent: :destroy

  attr_accessor :without_templates

  def default_view_state
    {
      projects: {
        active: { sort: 'new' },
        archived: { sort: 'new' },
        view_type: 'table'
      }
    }
  end

  def validate_view_state(view_state)
    if %w(new old atoz ztoa id_asc id_desc).exclude?(view_state.state.dig('projects', 'active', 'sort')) ||
       %w(new old atoz ztoa id_asc id_desc archived_new archived_old).exclude?(view_state.state.dig('projects', 'archived', 'sort')) ||
       %w(cards table).exclude?(view_state.state.dig('projects', 'view_type'))
      view_state.errors.add(:state, :wrong_state)
    end
  end

  def search_users(query = nil)
    a_query = "%#{query}%"
    users.where.not(confirmed_at: nil)
         .where('full_name ILIKE ? OR email ILIKE ?', a_query, a_query)
  end

  def storage_used
    by_assets = Asset.joins(:file_blob)
                     .where(assets: { team_id: id })
                     .select('active_storage_blobs.byte_size')

    by_tiny_mce_assets = TinyMceAsset.joins(:image_blob)
                                     .where(tiny_mce_assets: { team_id: id })
                                     .select('active_storage_blobs.byte_size')

    by_analytical_reports_my_module =
      AnalyticalReport.joins(:report_blob)
                      .joins("INNER JOIN my_modules ON my_modules.id = analytical_reports.reference_id
                               AND analytical_reports.reference_type = 'MyModule'")
                      .joins('INNER JOIN experiments ON experiments.id = my_modules.experiment_id')
                      .joins('INNER JOIN projects ON projects.id = experiments.project_id')
                      .where(projects: { team_id: id })
                      .select('active_storage_blobs.byte_size')

    by_analytical_reports_experiment =
      AnalyticalReport.joins(:report_blob)
                      .joins("INNER JOIN experiments ON experiments.id = analytical_reports.reference_id
                               AND analytical_reports.reference_type = 'Experiment'")
                      .joins('INNER JOIN projects ON projects.id = experiments.project_id')
                      .where(projects: { team_id: id })
                      .select('active_storage_blobs.byte_size')

    by_report_templates =
      ActiveStorage::Attachment
      .joins(:blob)
      .where(record_type: 'ReportTemplate',
              name: %w[odt_template_file docx_template_file odt_template_file_preview])
      .joins('INNER JOIN report_templates ON report_templates.id = active_storage_attachments.record_id')
      .joins("INNER JOIN protocols ON protocols.id = report_templates.subject_id
              AND report_templates.subject_type = 'Protocol'")
      .where(protocols: { team_id: id })
      .select('active_storage_blobs.byte_size')

    ActiveStorage::Blob
      .from("((#{by_assets.to_sql}) UNION ALL (#{by_tiny_mce_assets.to_sql}) UNION ALL " \
            "(#{by_analytical_reports_my_module.to_sql}) UNION ALL (#{by_analytical_reports_experiment.to_sql}) UNION ALL " \
            "(#{by_report_templates.to_sql})) AS active_storage_blobs")
      .sum(:byte_size)
  end

  # (re)calculate the space taken by this team
  def calculate_space_taken
    st = 0
    projects.includes(
      experiments: {
        my_modules: {
          protocols: { steps: :assets },
          results: { result_asset: :asset }
        }
      }
    ).find_each do |project|
      project.project_my_modules.find_each do |my_module|
        my_module.protocol.steps.find_each do |step|
          step.assets.find_each { |asset| st += asset.estimated_size }
          step.tiny_mce_assets.find_each { |tiny| st += tiny.estimated_size }
        end
        my_module.results.find_each do |result|
          st += result.asset.estimated_size if result.is_asset
          if result.is_text
            tiny_assets = TinyMceAsset.where(result_text: result.result_text)
            tiny_assets.find_each { |tiny| st += tiny.estimated_size }
          end
        end
      end
    end
    # project.experiments.each |experiment|
    self.space_taken = [st, Constants::MINIMAL_TEAM_SPACE_TAKEN].max
    Rails::logger.info "Team #{self.id}: " +
      "space (re)calculated to: " +
      "#{self.space_taken}B (#{number_to_human_size(self.space_taken)})"
  end

  # Take specified amount of bytes
  def take_space(space)
    orig_space = self.space_taken
    self.space_taken += space
    Rails::logger.info "Team #{self.id}: " +
      "space taken: " +
      "#{orig_space}B + #{space}B = " +
      "#{self.space_taken}B (#{number_to_human_size(self.space_taken)})"
  end

  # Release specified amount of bytes
  def release_space(space)
    orig_space = self.space_taken
    self.space_taken = [space_taken - space,
                        Constants::MINIMAL_TEAM_SPACE_TAKEN].max
    Rails::logger.info "Team #{self.id}: " +
      "space released: " +
      "#{orig_space}B - #{space}B = " +
      "#{self.space_taken}B (#{number_to_human_size(self.space_taken)})"
  end

  def protocol_keywords_list
    ProtocolKeyword.where(team: self).pluck(:name)
  end

  def self.deletion_prevention_enabled?
    ENV['DELETION_PREVENTION_ENABLED'] == 'true'
  end

  def self.data_integrity_settings_enabled?
    deletion_prevention_enabled? || RepositoryBase.inventory_integrity_enabled?
  end

  def self.by_activity_subjects(subjects)
    team_ids = []
    valid_subjects = subjects.select { |k| Extends::SEARCHABLE_ACTIVITY_SUBJECT_TYPES.include?(k.to_s) }
    valid_subjects.each do |subject_name, subject_id|
      subject = subject_name.to_s.constantize.find_by(id: subject_id)
      next if subject.blank?

      team_ids << subject.team.id
    end
    where(id: team_ids.uniq)
  end

  def self.global_activity_filter(filters, search_query)
    query = where_attributes_like(:name, search_query)
    if filters[:users]
      user_teams = User.where(id: filters[:users]).joins(:teams).group(:team_id).select(:team_id)
      query = query.where(id: user_teams)
    end
    query = query.by_activity_subjects(filters[:subjects]) if filters[:subjects].present?
    query
  end

  def shared_task_count
    shareable_links.count
  end

  # override attribute getters/setters for now, to ensure support throughout the app
  def shareable_links_enabled=(value)
    settings['task_sharing_enabled'] = value
  end

  def shareable_links_enabled?
    settings['task_sharing_enabled'] == true
  end

  def protocol_steps_deletion_enabled?
    !Team.deletion_prevention_enabled? || settings['protocol_steps_deletion_enabled']
  end

  def result_deletion_enabled?
    !Team.deletion_prevention_enabled? || settings['result_deletion_enabled']
  end

  private

  def generate_template_project
    return if without_templates
    TemplatesService.new.delay(queue: :templates).update_team(self)
  end

  def create_default_label_templates
    ZebraLabelTemplate.default.update(team: self, default: true)
    ZebraLabelTemplate.default_203dpi.update(team: self, default: false)
    FluicsLabelTemplate.default.update(team: self, default: true)
  end

  def create_default_repository_templates
    RepositoryTemplate.default.update(team: self)
    RepositoryTemplate.cell_lines.update(team: self)
    RepositoryTemplate.equipment.update(team: self)
    RepositoryTemplate.chemicals_and_reagents.update(team: self)
  end

  def init_default_settings
    self.settings = Extends::DEFAULT_TEAM_SETTINGS
  end
end
