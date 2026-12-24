# frozen_string_literal: true

class Asset < ApplicationRecord
  ID_PREFIX = 'FL'

  include PrefixedIdModel
  include SearchableModel
  include DatabaseHelper
  include WopiUtil
  include ActiveStorageFileUtil
  include ActiveStorageConcerns
  include ActiveStorageHelper
  include VersionedAttachments
  include ArchivableModel
  include ObservableModel

  require 'tempfile'
  # Lock duration set to 30 minutes
  WOPI_LOCK_DURATION = 60 * 30
  SEARCHABLE_ATTRIBUTES = ['active_storage_blobs.filename', 'asset_text_data.data_vector'].freeze

  enum :view_mode, { thumbnail: 0, list: 1, inline: 2 }

  # ActiveStorage configuration
  has_one_versioned_attached :file
  has_one_versioned_attached :preview_image
  has_one_attached :file_pdf_preview

  # Asset validation
  # This could cause some problems if you create empty asset and want to
  # assign it to result
  validate :step_or_result_or_repository_asset_value
  validate :check_file_size, on: :on_api_upload
  validates :file_title, length: { maximum: 50 }, allow_blank: true

  belongs_to :created_by, class_name: 'User', optional: true
  belongs_to :last_modified_by, class_name: 'User', optional: true
  belongs_to :team, optional: true
  belongs_to :archived_by, class_name: 'User', optional: true
  belongs_to :restored_by, class_name: 'User', optional: true
  has_one :step_asset, inverse_of: :asset, dependent: :destroy
  has_one :step, through: :step_asset, touch: true
  has_one :result_asset, inverse_of: :asset, dependent: :destroy
  has_one :result, through: :result_asset, touch: true, class_name: 'ResultBase'
  has_one :repository_asset_value, inverse_of: :asset, dependent: :destroy
  has_one :repository_cell, through: :repository_asset_value, touch: true
  has_many :report_elements, inverse_of: :asset, dependent: :destroy
  has_one :asset_text_datum, inverse_of: :asset, dependent: :destroy
  has_many :asset_sync_tokens, dependent: :destroy

  scope :sort_assets, lambda { |sort_value = 'new'|
    sort = case sort_value
           when 'old' then { created_at: :asc }
           when 'atoz' then { 'active_storage_blobs.filename': :asc }
           when 'ztoa' then { 'active_storage_blobs.filename': :desc }
           else { created_at: :desc }
           end

    joins(file_attachment: :blob).order(sort)
  }

  scope :pdfs, lambda {
    joins(file_attachment: :blob)
      .where(active_storage_blobs: { content_type: 'application/pdf' })
  }

  scope :with_active_step, -> { where(steps: { archived: false }) }
  scope :with_active_result, -> { where(results: { archived: false }) }

  attr_accessor :file_content, :file_info, :snapshot

  before_save :reset_file_processing, if: -> { file.new_record? }

  def self.search(
    user,
    include_archived,
    query = nil,
    teams = user.teams,
    _options = {}
  )
    assets_in_steps = Asset.joins(:step)
                           .where(steps: { protocol: Protocol.search(user, include_archived, nil, teams) })
                           .select(:id)
    assets_in_steps = assets_in_steps.active.with_active_step unless include_archived

    assets_in_template_steps =
      Asset.joins(:step)
           .where(steps: { protocol: Protocol.search(user, include_archived, nil, teams, { in_repository: true }) })
           .select(:id)

    assets_in_results = Asset.joins(:result)
                             .where(results: { id: Result.search(user, include_archived, nil, teams) })
                             .select(:id)

    assets_in_results = assets_in_results.active.with_active_result unless include_archived

    assets_in_inventories = Asset.joins(repository_cell: { repository_column: :repository })
                                 .where(repositories: {
                                          id: Repository.with_granted_permissions(user, RepositoryPermissions::READ).select(:id),
                                          team_id: teams
                                        })
                                 .where.not(repositories: { type: 'RepositorySnapshot' })
                                 .select(:id)

    assets = distinct.where('assets.id IN (?) OR assets.id IN (?) OR assets.id IN (?) OR assets.id IN (?)',
                            assets_in_steps, assets_in_results, assets_in_inventories, assets_in_template_steps)

    Asset.left_outer_joins(:asset_text_datum)
         .joins(file_attachment: :blob)
         .from(assets, 'assets')
         .where_attributes_like_boolean(SEARCHABLE_ATTRIBUTES, query)
  end

  def blob
    file&.blob
  end

  def previewable?
    return false unless preview_image.attached? || file.attached?

    previewable_document?(blob) || previewable_image?
  end

  def preview_attachment
    preview_image.attached? ? preview_image : file
  end

  def medium_preview
    preview_attachment.representation(resize_to_limit: Constants::MEDIUM_PIC_FORMAT, format: image_preview_format(blob))
  end

  def large_preview
    preview_attachment.representation(resize_to_limit: Constants::LARGE_PIC_FORMAT, format: image_preview_format(blob))
  end

  def preview_status
    return 'not_previewable' unless previewable?
    return 'failed' if preview_failed?
    return 'ready' if preview_generated?
    return 'processing' if file_processing?

    'ready'
  end

  def file_name
    return '' unless file.attached?

    file.blob&.filename&.sanitized
  end

  def preview_image_file_name
    return '' unless preview_image.attached?

    preview_image.blob&.filename&.sanitized
  end

  def render_file_name
    if file.attached? && file.metadata['asset_type']
      file.metadata['name']
    else
      file_name
    end
  end

  def file_size
    return 0 unless file.attached?

    file.blob&.byte_size
  end

  def content_type
    return '' unless file.attached?

    file&.blob&.content_type
  end

  def duplicate(new_name: nil, include_file_versions: false, created_by: nil)
    new_asset = dup
    file.filename = new_name if new_name

    if created_by
      new_asset.created_by = created_by
      new_asset.last_modified_by = created_by
    end

    return unless new_asset.save

    duplicate_file(new_asset, new_name: new_name, include_file_versions: include_file_versions)

    new_asset
  end

  def duplicate_blob(blob, attach_method, metadata: nil)
    new_blob = nil

    blob.open do |tmp_file|
      # Analyzed flag should be removed in order to run a new text extraction job needed for search
      new_blob = ActiveStorage::Blob.create_and_upload!(
        io: tmp_file,
        filename: blob.filename,
        metadata: (metadata || blob.metadata).except(:analyzed)
      )

      attach_method.call(new_blob)
    end

    new_blob
  end

  def duplicate_file_versions(to_asset)
    previous_files.map(&:blob).sort_by(&:created_at).each do |blob|
      duplicate_blob(blob, to_asset.previous_files.method(:attach)) # .update_column(:created_at, blob.created_at)
    end
  end

  def duplicate_file(to_asset, new_name: nil, include_file_versions: false)
    return unless file.attached?

    raise ArgumentError, 'Destination asset should be persisted first!' unless to_asset.persisted?

    metadata = file.blob.metadata.dup

    # set new name in metadata for OVE and MarvinJS files
    if new_name && file.blob.metadata['asset_type'].in?(%w(gene_sequence marvinjs))
      new_metadata_name = File.basename(new_name, File.extname(new_name))
      metadata['name'] = new_metadata_name
    end

    unless include_file_versions
      metadata.delete('version')
      metadata.delete('restored_from_version')
      metadata['created_by_id'] = to_asset.created_by_id
    end

    duplicate_file_versions(to_asset) if include_file_versions
    duplicate_blob(blob, to_asset.method(:attach_file_version), metadata: metadata)
    duplicate_blob(preview_image.blob, to_asset.method(:attach_preview_image_version)) if preview_image.attached?

    to_asset.post_process_file
  end

  def image?
    content_type =~ %r{^image/#{Regexp.union(Constants::WHITELISTED_IMAGE_TYPES)}}
  end

  def text?
    Constants::TEXT_EXTRACT_FILE_TYPES.any? do |v|
      file&.blob&.content_type&.start_with? v
    end
  end

  def marvinjs?
    file.metadata[:asset_type] == 'marvinjs'
  end

  def pdf_preview_ready?
    # PDF files are served as they are, no conversion needed
    return true if pdf?
    return false if pdf_preview_processing
    return true if file_pdf_preview.attached?
    return false unless previewable_document?(blob)

    PdfPreviewJob.perform_later(id)
    ActiveRecord::Base.no_touching { update(pdf_preview_processing: true) }
    false
  end

  def pdf?
    content_type == 'application/pdf'
  end

  # Attachment holding PDF version of the file, for PDF files that is the original file
  def pdf_attachment
    pdf? ? file : file_pdf_preview
  end

  def pdf_previewable?
    pdf? || (previewable_document?(blob) && Rails.application.config.x.enable_pdf_previews)
  end

  def post_process_file
    # Update asset's estimated size immediately
    update_estimated_size unless text? || marvinjs?

    if Rails.application.config.x.enable_pdf_previews && !pdf? && previewable_document?(blob)
      PdfPreviewJob.perform_later(id)
      ActiveRecord::Base.no_touching { update(pdf_preview_processing: true) }
    end
  end

  # If team is provided, its space_taken
  # is updated as well
  def update_estimated_size
    return if file_size.blank?

    es = file_size
    if asset_text_datum.present? && asset_text_datum.persisted?
      asset_text_datum.reload
      es += get_octet_length_record(asset_text_datum, :data_vector)
    end
    es *= Constants::ASSET_ESTIMATED_SIZE_FACTOR
    update(estimated_size: es)
    Rails.logger.info "Asset #{id}: Estimated size successfully calculated"

    # Finally, update team's space
    if team.present?
      team.take_space(es)
      team.save
    end
  end

  def can_perform_action(action)
    if ENV['WOPI_ENABLED'] == 'true'
      file_ext = file_name.split('.').last&.downcase

      if file_ext == 'wopitest' &&
         (!ENV['WOPI_TEST_ENABLED'] || ENV['WOPI_TEST_ENABLED'] == 'false')
        return false
      end

      action = get_action(file_ext, action)
      return false if action.nil?

      true
    else
      false
    end
  end

  def get_action_url(user, action, with_tokens = true)
    file_ext = file_name.split('.').last&.downcase
    action = get_action(file_ext, action)
    if !action.nil?
      action_url = action[:urlsrc]

      # Extract only the licenced user flag parameter
      is_licenced_user = ENV['WOPI_BUSINESS_USERS'] == 'true' && action_url.include?('IsLicensedUser=BUSINESS_USER')
      action_url = action_url.split(/<.*>/).first + "IsLicencedUser=#{is_licenced_user ? 1 : 0}"

      rest_url = Rails.application.routes.url_helpers.wopi_rest_endpoint_url(
        host: ENV['WOPI_ENDPOINT_URL'],
        id: id
      )
      action_url += "&WOPISrc=#{rest_url}"
      if with_tokens
        token = user.get_wopi_token
        action_url + "&access_token=#{token.token}"\
        "&access_token_ttl=#{(token.ttl * 1000)}"
      else
        action_url
      end
    else
      return nil
    end
  end

  def favicon_url(action)
    file_ext = file_name.split('.').last&.downcase
    action = get_action(file_ext, action)
    action[:icon] if action[:icon]
  end

  # wopi_locked?, wopi_lock_asset and wopi_refresh_lock rely on the asset
  # being locked in the database to prevent race conditions
  def wopi_locked?
    wopi_unlock_expired
    !wopi_lock.nil?
  end

  def wopi_lock_asset(lock_string)
    self.wopi_lock = lock_string
    self.wopi_lock_ttl = Time.now.to_i + WOPI_LOCK_DURATION
    save!
  end

  def wopi_refresh_lock
    self.wopi_lock_ttl = Time.now.to_i + WOPI_LOCK_DURATION
    save!
  end

  def wopi_unlock
    self.wopi_lock = nil
    self.wopi_lock_ttl = nil
    save!
  end

  def wopi_unlock_expired
    if !wopi_lock_ttl.nil? && wopi_lock_ttl < Time.now.to_i
      with_lock do
        self.wopi_lock = nil
        self.wopi_lock_ttl = nil
        save!
      end
    end
  end

  def put_wopi_contents(new_file)
    new_file.rewind
    if file_size.zero? && version.zero?
      # wopi client  puts initial blanc file therefore skipping version creation
      file.attach(io: new_file, filename: file_name)
    else
      attach_file_version(io: new_file, filename: file_name)
    end
    self.version = version.nil? ? 1 : version + 1
    save
  end

  def editable_image?
    (%r{^image/#{Regexp.union(Constants::WHITELISTED_IMAGE_TYPES_EDITABLE)}} =~ file.content_type).present?
  end

  def generate_base64(style)
    return convert_variant_to_base64(medium_preview) if style == :medium
  end

  def my_module
    (result || step)&.my_module
  end

  def parent
    step || result || repository_cell
  end

  def rename_file(new_name)
    if file.attached?
      asset_type = file.metadata['asset_type']
      new_filename = case asset_type
                     when 'marvinjs'
                       "#{new_name}.jpg"
                     when 'gene_sequence'
                       "#{new_name}.json"
                     else
                       new_name
                     end

      updated_metadata = file.blob.metadata.merge('name' => new_name)

      if %w(marvinjs gene_sequence).include?(asset_type)
        file.blob.update!(
          filename: new_filename,
          metadata: updated_metadata
        )
      else
        file.blob.update!(filename: new_filename)
      end

      if asset_type == 'gene_sequence' && preview_image.attached?
        new_image_filename = "#{new_name}.png"
        preview_image.blob.update!(filename: new_image_filename)
      end

      # rubocop:disable Rails/SkipsModelValidations
      touch
      # rubocop:enable Rails/SkipsModelValidations
    end
  end

  def wopi_filename_valid?(file_name)
    # Check that filename without extension is not blank
    if file_name[0..-6].blank?
      errors.add(
        :file,
        I18n.t('general.text.not_blank')
      )
    end
    # Check maximum filename length
    if file_name.length > Constants::FILENAME_MAX_LENGTH
      errors.add(
        :file,
        I18n.t(
          'general.file.file_name_too_long',
          limit: Constants::FILENAME_MAX_LENGTH
        )
      )
    end
    errors.blank?
  end

  private

  def tempdir
    Rails.root.join('tmp')
  end

  def previewable_image?
    preview_image.attached? ||
      file.blob&.content_type&.match?(%r{^image/#{Regexp.union(Constants::WHITELISTED_IMAGE_TYPES)}})
  end

  def preview_failed?
    preview_attachment.blob.metadata['preview_failed'].present?
  end

  def preview_generated?
    medium_preview.image&.attached? || false
  end

  def step_or_result_or_repository_asset_value
    # We must allow both step and result to be blank because of GUI
    # (even though it's not really a "valid" asset)
    if step.present? && result.present? ||
       step.present? && repository_asset_value.present? ||
       result.present? && repository_asset_value.present?
      errors.add(
        :base,
        'Asset can only be result or step or repository cell, not ever.'
      )
    end
  end

  def check_file_size
    if file.attached?
      if file.blob.byte_size > Rails.application.config.x.file_max_size_mb.megabytes
        errors.add(:file, I18n.t('activerecord.errors.models.asset.attributes.file.too_big'))
      end
    end
  end

  def reset_file_processing
    self.file_processing = false
  end

  def changed_by
    last_modified_by
  end
end
