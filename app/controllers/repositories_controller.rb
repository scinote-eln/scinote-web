# frozen_string_literal: true

class RepositoriesController < ApplicationController
  include InventoriesHelper
  include InputSanitizeHelper
  include ActionView::Helpers::TagHelper
  include ActionView::Context
  include IconsHelper
  include TeamsHelper
  include MyModulesHelper
  include UserRolesHelper
  include TeamAssignmentsActions

  before_action :switch_team_with_param, only: %i(index)
  before_action :load_repository, except: %i(index create create_modal archive restore actions_toolbar
                                             export_repositories list user_roles)
  before_action :load_repositories, only: %i(index actions_toolbar)
  before_action :load_repositories_for_archiving, only: :archive
  before_action :load_repositories_for_restoring, only: :restore
  before_action :check_view_permissions, except: %i(index create_modal create update destroy parse_sheet
                                                    import_records archive restore actions_toolbar
                                                    export_repositories list user_roles)
  before_action :check_manage_permissions, only: %i(rename_modal update update_unique_item_names)
  before_action :check_inventory_integrity_enabled, only: :update_unique_item_names
  before_action :check_manage_rows_permissions,
                only: %i(duplicates_scan_status export_duplicates dismiss_duplicates_banner)
  before_action :check_enforce_table_state_permissions, only: :update_table_state
  before_action :check_delete_permissions, only: %i(destroy destroy_modal)
  before_action :check_archive_permissions, only: %i(archive restore)
  before_action :check_create_permissions, only: %i(create_modal create)
  before_action :check_copy_permissions, only: %i(copy_modal copy)
  before_action :set_inline_name_editing, only: %i(show)
  before_action :load_repository_row, only: %i(show)
  before_action :set_breadcrumbs_items, only: %i(index show)
  before_action :validate_file_type, only: %i(export_repository export_repositories)

  layout 'fluid'

  def index
    respond_to do |format|
      format.html do
        render 'index'
      end
      format.json do
        repositories = Lists::RepositoriesService.new(@repositories, params, user: current_user).call
        render json: repositories, each_serializer: Lists::RepositorySerializer, user: current_user,
               meta: pagination_dict(repositories)
      end
    end
  end

  def list
    repositories = if params[:appendable] == 'true'
                     Repository.appendable_by_user(current_user)
                   elsif params[:manageable] == 'true'
                     Repository.with_granted_permissions(current_user, RepositoryPermissions::ROWS_UPDATE, current_team)
                   else
                     Repository.readable_by_user(current_user, current_team)
                   end
    results = repositories.select(:id, :name, 'LOWER(repositories.name)', :team_id)
    results = results.name_like(params[:query]) if params[:query].present?
    results = results.joins(:repository_rows).distinct if params[:non_empty].present?
    results = results.active if params[:active].present?

    render json: { data: results.order('LOWER(repositories.name) asc').map { |r|
      [
        r.id,
        r.name,
        {
          shared: r.shared_with?(current_team),
        }
      ]
    } }
  end

  def rows_list
    results = @repository.repository_rows
    if params[:query].present?
      results = results.where_attributes_like(
        ['repository_rows.name', RepositoryRow::PREFIXED_ID_SQL],
        params[:query]
      )
    end
    results = results.active if params[:active].present?

    if params[:my_module_id].present?
      my_module = MyModule.readable_by_user(current_user).find_by(id: params[:my_module_id])
      results = results.where.not(id: my_module.repository_rows.select(:id)) if my_module
    end

    if params[:protocol_id].present?
      protocol = Protocol.readable_by_user(current_user).find_by(id: params[:protocol_id])
      results = results.where.not(id: protocol.repository_rows.select(:id)) if protocol
    end

    results = results.order('LOWER(repository_rows.name) asc').page(params[:page])

    results_extended = nil

    if params[:preselected_rows].present?
      preselected_rows = RepositoryRow.where(id: params[:preselected_rows]).order('LOWER(repository_rows.name) asc')
      results = results.where.not(id: params[:preselected_rows])
      results_extended = preselected_rows + results if params[:page].to_i == 1
    end

    render json: {
      paginated: true,
      next_page: results.next_page,
      data: (results_extended || results).map { |r| [r.id, r.name] }
    }
  end

  def show
    respond_to do |format|
      format.html do
        @display_edit_button = can_create_repository_rows?(@repository)
        @display_delete_button = can_delete_repository_rows?(@repository)
        @display_duplicate_button = can_create_repository_rows?(@repository)
        @snapshot_provisioning = @repository.repository_snapshots.provisioning.any?

        @busy_printer = LabelPrinter.where.not(current_print_job_ids: []).first
      end
      format.json do
        # render serialized repository json
        render json: @repository, serializer: RepositorySerializer
      end
    end
  end

  def table_toolbar
    render json: {
      html: render_to_string(partial: 'repositories/toolbar_buttons', locals: { view_mode: params[:view_mode]})
    }
  end

  def status
    render json: {
      editable: can_manage_repository_rows?(@repository),
      snapshot_provisioning: @repository.repository_snapshots.provisioning.any?
    }
  end

  def load_table
    render json: {
      html: render_to_string(partial: 'repositories/repository_table',
                             locals: {
                               repository: @repository,
                               repository_index_link: repository_table_index_path(@repository)
                             })
    }
  end

  def create_modal
    @repository = Repository.new
    render json: {
      html: render_to_string(partial: 'create_repository_modal', formats: :html)
    }
  end

  def hide_reminders
    # synchronously hide currently visible reminders
    if params[:visible_reminder_repository_row_ids].present?
      repository_cell_ids =
        RepositoryCell.joins(:repository_row)
                      .where(repository_rows: { id: params[:visible_reminder_repository_row_ids] })
                      .where.not(id: current_user.hidden_repository_cell_reminders.select(:repository_cell_id))
                      .with_active_reminder(current_user).pluck(:id)

      HiddenRepositoryCellReminder.import(
        repository_cell_ids.map { |id| { repository_cell_id: id, user_id: current_user.id } }
      )
    end

    # offload the rest to background job
    HideRepositoryRemindersJob.perform_later(@repository, current_user.id)

    render json: { status: :ok }, status: :accepted
  end

  def create
    Repository.transaction do
      @repository = Repository.new(team: current_team, created_by: current_user)
      @repository.assign_attributes(repository_params)
      @repository.enforce_unique_item_names =
        RepositoryBase.inventory_integrity_enabled? && (ActiveModel::Type::Boolean.new.cast(params.dig(:repository, :enforce_unique_item_names)) || false)
      @repository.unique_item_names_case_sensitive = @repository.enforce_unique_item_names &&
                                                     ActiveModel::Type::Boolean.new.cast(
                                                       params.dig(:repository, :unique_item_names_case_sensitive)
                                                     ) != false

      @repository.save!
      log_activity(:create_inventory)

      repository_template = current_team.repository_templates.find_by(id: repository_params[:repository_template_id])
      if repository_template.present?
        repository_template.column_definitions&.each do |column_attributes|
          service = RepositoryColumns::CreateColumnService
                    .call(user: current_user, repository: @repository, team: current_team,
                          column_type: column_attributes['column_type'],
                          params: column_attributes['params'].with_indifferent_access)
          unless service.succeed?
            render json: service.errors, status: :unprocessable_entity
            raise ActiveRecord::Rollback
          end
        end
      end

      create_team_assignment(@repository, :repository_access_granted_all_team_members)
      render json: { message: t('repositories.index.modal_create.success_flash_html', name: @repository.name) }
    rescue ActiveRecord::RecordInvalid => e
      Rails.logger.error e.message
      render json: @repository.errors, status: :unprocessable_entity
      raise ActiveRecord::Rollback
    end
  end

  def destroy_modal
    render json: {
      html: render_to_string(
        partial: 'delete_repository_modal',
        formats: :html
      )
    }
  end

  def archive
    service = Repositories::ArchiveRepositoryService.call(repositories: @repositories,
                                                          user: current_user,
                                                          team: current_team)
    if service.succeed?
      render json: { message: t('repositories.archive_inventories.success_flash') }, status: :ok
    else
      render json: { message: service.error_message }, status: :unprocessable_entity
    end
  end

  def restore
    service = Repositories::RestoreRepositoryService.call(repositories: @repositories,
                                                          user: current_user,
                                                          team: current_team)
    if service.succeed?
      render json: { message: t('repositories.restore_inventories.success_flash') }, status: :ok
    else
      render json: { message: service.error_message }, status: :unprocessable_entity
    end
  end

  def destroy
    log_activity(:delete_inventory) # Log before delete id

    @repository.discard
    @repository.destroy_discarded(current_user.id)

    render json: {
      message: t('repositories.index.delete_flash', name: @repository.name)
    }
  end

  def update_table_state
    if @repository.update(table_state_params)
      render json: {
        enforce_table_state: @repository.enforce_table_state,
        default_table_state: @repository.default_table_state
      }
    else
      render json: @repository.errors, status: :unprocessable_entity
    end
  end

  def update_unique_item_names
    if @repository.update(unique_item_names_params)
      render json: {
        enforce_unique_item_names: @repository.enforce_unique_item_names,
        unique_item_names_case_sensitive: @repository.unique_item_names_case_sensitive
      }
    else
      errors = @repository.errors.as_json
      if @repository.errors.of_kind?(:enforce_unique_item_names, :duplicates_exist)
        @repository.scan_for_duplicates!(Repository::UNIQUENESS_SCAN_NAME_TARGET,
                                         @repository.unique_item_names_case_sensitive?)
        errors[:duplicates_scan] = @repository.duplicates_scan_status
      end
      render json: errors, status: :unprocessable_content
    end
  end

  def duplicates_scan_status
    render json: @repository.duplicates_scan_status
  end

  def dismiss_duplicates_banner
    @repository.dismiss_duplicates_banner!
    head :ok
  end

  def export_duplicates
    row_ids = duplicate_row_ids_in_table_order
    if row_ids.any? && params[:header_ids].present?
      RepositoryZipExportJob.perform_later(
        user_id: current_user.id,
        params: { repository_id: @repository.id, row_ids: row_ids, header_ids: params[:header_ids] },
        file_type: 'xlsx'
      )
      log_activity(:export_inventory_items)
      render json: { message: t('zip_export.export_request_success') }
    else
      render json: { message: t('zip_export.export_error') }, status: :unprocessable_content
    end
  end

  def rename_modal
    render json: {
      html: render_to_string(partial: 'rename_repository_modal', formats: :html)
    }
  end

  def update
    @repository.update(repository_params)

    if @repository.save
      log_activity(:rename_inventory) # Acton only for renaming

      render json: { url: team_repositories_path }
    else
      render json: @repository.errors, status: :unprocessable_entity
    end
  end

  def copy_modal
    @tmp_repository = Repository.new(
      team: current_team,
      created_by: current_user,
      name: @repository.name
    )
    render json: {
      html: render_to_string(partial: 'copy_repository_modal', formats: :html)
    }
  end

  def copy
    @tmp_repository = Repository.new(
      team: current_team,
      created_by: current_user
    )
    @tmp_repository.assign_attributes(repository_params)

    if !@tmp_repository.valid?
      render json: @tmp_repository.errors, status: :unprocessable_entity
    else
      copied_repository = @repository.copy(current_user, @tmp_repository.name)
      old_repo_stock_column = @repository.repository_columns.find_by(data_type: 'RepositoryStockValue')
      copied_repo_stock_column = copied_repository.repository_columns.find_by(data_type: 'RepositoryStockValue')

      if old_repo_stock_column && copied_repo_stock_column
        old_repo_stock_column.repository_stock_unit_items.each do |item|
          copied_item = item.dup
          copied_repo_stock_column.repository_stock_unit_items << copied_item
        end
        copied_repository.save!
      end

      if !copied_repository
        render json: { name: ['Server error'] }, status: :unprocessable_entity
      else
        render json: {
          message: t('repositories.index.copy_flash', old: @repository.name, new: copied_repository.name)
        }
      end
    end
  end

  # AJAX actions
  def repository_table_index
    render json: ::RepositoryDatatable.new(view_context, @repository, nil, current_user)
  end

  def parse_sheet
    render_403 unless can_create_repository_rows?(@repository)

    unless import_params[:file]
      unprocessable_entity_repository_response(t('repositories.parse_sheet.errors.no_file_selected'))
      return
    end
    begin
      parsed_file = ImportRepository::ParseRepository.new(
        file: import_params[:file],
        repository: @repository,
        date_format: current_user.settings['date_format'],
        session: session
      )
      if parsed_file.too_large?
        render json: { error: t('general.file.size_exceeded', file_size: Rails.configuration.x.inventory_import_max_size_mb) },
               status: :unprocessable_entity
      elsif parsed_file.has_too_many_rows?
        render json: { error: t('repositories.import_records.error_message.items_limit',
                                items_size: Constants::IMPORT_REPOSITORY_ITEMS_LIMIT) }, status: :unprocessable_entity
      elsif parsed_file.has_too_little_rows?
        render json: { error: t('repositories.parse_sheet.errors.items_min_limit') },
               status: :unprocessable_entity
      else
        @import_data = parsed_file.data

        if @import_data.header.blank? || @import_data.columns.blank?
          return render json: { error: t('repositories.parse_sheet.errors.empty_file') }, status: :unprocessable_entity
        end

        if (@temp_file = parsed_file.generate_temp_file)
          render json: { import_data: @import_data, temp_file: @temp_file }
        else
          render json: { error: t('repositories.parse_sheet.errors.temp_file_failure') }, status: :unprocessable_entity
        end
      end
    rescue ArgumentError, CSV::MalformedCSVError
      render json: { error: t('repositories.parse_sheet.errors.invalid_file', encoding: ''.encoding) },
             status: :unprocessable_entity
    rescue TypeError
      render json: { error: t('repositories.parse_sheet.errors.invalid_extension') }, status: :unprocessable_entity
    end
  end

  def import_records
    return render_403 unless can_create_repository_rows?(@repository)

    # Check if there exist mapping for repository record (it's mandatory)
    if import_params[:mappings].present? && import_params[:mappings].value?('-1')
      status = ImportRepository::ImportRecords
               .new(
                 temp_file: TempFile.find_by(id: import_params[:file_id], session_id: session.id.to_s),
                 repository: @repository,
                 mappings: import_params[:mappings],
                 session: session,
                 user: current_user,
                 can_edit_existing_items: import_params[:can_edit_existing_items],
                 should_overwrite_with_empty_cells: import_params[:should_overwrite_with_empty_cells],
                 preview: import_params[:preview]
               ).import!
      message = t('repositories.import_records.partial_success_flash',
                  successful_rows_count: (status[:created_rows_count] + status[:updated_rows_count]),
                  total_rows_count: status[:total_rows_count])

      if status[:status] == :ok
        unless import_params[:preview] || (status[:created_rows_count] + status[:updated_rows_count]).zero?
          log_activity(
            :inventory_items_added_or_updated_with_import,
            created_rows_count: status[:created_rows_count],
            updated_rows_count: status[:updated_rows_count]
          )
        end

        render json: import_params[:preview] ? status : { message: message }, status: :ok
      else
        render json: { message: message }, status: :unprocessable_entity
      end
    else
      render json: { error: t('repositories.import_records.error_message.mapping_error') },
             status: :unprocessable_entity
    end
  end

  def export_empty_repository
    legacy_mapping = Repository::REPOSITORY_LEGACY_COLUMNS_MAPPING.dup
    legacy_mapping[:connections_count] = -11 if Repository.repository_row_connections_enabled?
    @repository.repository_columns.each do |column|
      if column.data_type == 'RepositoryStockValue'
        legacy_mapping[:stock] = column.id
      else
        legacy_mapping["col_#{column.id}".to_sym] = column.id
      end
    end

    user_settings = current_user.user_settings.find_by(key: "repository_table_#{@repository.id}_active_table_state")

    col_ids = []
    if user_settings.present? && user_settings.value.present?
      pinned_sorted = user_settings.value['columnsState'].select { |column_state| column_state['pinned'] == 'left' }.concat(user_settings.value['columnsState'].reject { |column_state| column_state['pinned'] == 'left' })
      pinned_sorted.each do |column_state|
        col_ids << legacy_mapping[column_state['colId'].to_sym]
      end
    else
      col_ids = legacy_mapping.map { |_k, v| v }
    end

    xlsx = RepositoryXlsxExport.to_empty_xlsx(@repository, col_ids)

    send_data(
      xlsx,
      filename: "#{@repository.name.gsub(/\s/, '_')}_template_#{Date.current}.xlsx",
      type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
    )
  end

  def export_repository
    if params[:row_ids] && params[:header_ids]
      RepositoryZipExportJob.perform_later(
        user_id: current_user.id,
        params: {
          repository_id: @repository.id,
          row_ids: params[:row_ids],
          header_ids: params[:header_ids]
        },
        file_type: params[:file_type]
      )
      update_user_export_file_type if current_user.repository_export_file_type != params[:file_type]
      log_activity(:export_inventory_items)
      render json: { message: t('zip_export.export_request_success') }
    else
      render json: { message: t('zip_export.export_error') }, status: :unprocessable_entity
    end
  end

  def export_repositories
    repositories = Repository.readable_by_user(current_user, current_team).where(id: params[:repository_ids])
    if repositories.present?
      RepositoriesExportJob
        .perform_later(params[:file_type], repositories.pluck(:id), user_id: current_user.id, team_id: current_team.id)
      update_user_export_file_type if current_user.repository_export_file_type != params[:file_type]
      log_activity(:export_inventories, inventories: repositories.pluck(:name).join(', '))
      render json: { message: t('zip_export.export_request_success') }
    else
      render json: { message: t('zip_export.export_error') }, status: :unprocessable_entity
    end
  end

  def export_repository_stock_items
    repository_rows = @repository.repository_rows.where(id: params[:row_ids]).pluck(:id, :name)
    if repository_rows.any?
      RepositoryStockZipExportJob.perform_later(
        user_id: current_user.id,
        params: {
          repository_row_ids: repository_rows.map { |row| row[0] }
        }
      )
      log_activity(
        :export_inventory_stock_consumption,
        inventory_items: repository_rows.map { |row| row[1] }.join(', ')
      )
      render json: { message: t('zip_export.export_request_success') }
    else
      render json: { message: t('zip_export.export_error') }, status: :unprocessable_entity
    end
  end

  def export_repository_stock_items_modal
    render json: {
      export_consumption_url: export_repository_stock_items_repository_path(@repository),
      name: @repository.name
    }
  end

  def assigned_my_modules
    my_modules = MyModule.joins(:repository_rows).where(repository_rows: { repository: @repository })
                         .readable_by_user(current_user).distinct
    render json: {data: grouped_by_prj_exp(my_modules).map { |g|
                          {
                            label: "#{g[:project_name]} / #{g[:experiment_name]}", options: g[:tasks].map do |t|
                              { label: t.name, value: t.id }
                            end
                          }
                        } }
  end

  def repository_users
    rows_type = params[:archived_by].present? ? :archived_repository_rows : :created_repository_rows
    users = User.joins(rows_type)
                .where(rows_type => { repository: @repository })
                .group(:id)

    render json: { users: users.map do |u|
                            {
                              label: u.full_name,
                              value: u.id,
                              params: {
                                email: u.email, avatar_url: u.avatar_url('icon_small')
                              }
                            }
                          end }
  end

  def actions_toolbar
    selected_repositories = @repositories.where(id: JSON.parse(params[:items]).pluck('id'))
    render json: {
      actions:
        Toolbars::RepositoriesService.new(
          selected_repositories,
          current_user
        ).actions
    }
  end

  def user_roles
    render json: { data: user_roles_collection(Repository.new).map(&:reverse) }
  end

  def permissions
    render json: {
      create_equipment_bookings: can_create_equipment_bookings?(@repository),
      manage_equipment_bookings: can_manage_equipment_bookings?(@repository)
    }
  end

  private

  def duplicate_row_ids_in_table_order
    list_params = params.permit(order: %i(column dir)).merge(show_duplicates: 'true')
    Lists::RepositoryRowsService.new(@repository, list_params, user: current_user,
                                     paginate: false, preload_cells: false, disable_reminders: true)
                                .call
                                .where(uniqueness_conflict: true, archived: false)
                                .order('repository_rows.id')
                                .map(&:id)
  end

  def load_repository
    repository_id = params[:id] || params[:repository_id]
    @repository = Repository.readable_by_user(current_user, current_user.teams).find_by(id: repository_id)
    render_404 unless @repository
  end

  def load_repositories
    @repositories =
      if can_manage_team?(current_team)
        # Team owners see all repositories in the team
        current_team.repositories.or(Repository.shared_with_team(current_team))
      else
        Repository.readable_by_user(current_user, current_team)
      end
  end

  def load_repositories_for_archiving
    @repositories = current_team.repositories.active.where(id: params[:repository_ids])
  end

  def load_repositories_for_restoring
    @repositories = current_team.repositories.archived.where(id: params[:repository_ids])
  end

  def load_repository_row
    @repository_row = nil
    @repository_row_landing_page = true if params[:landing_page].present?
    return if params[:row_id].blank?

    @repository_row = @repository.repository_rows.find_by(id: params[:row_id])
  end

  def set_inline_name_editing
    return unless can_manage_repository?(@repository)

    @inline_editable_title_config = {
      name: 'title',
      params_group: 'repository',
      item_id: @repository.id,
      field_to_udpate: 'name',
      path_to_update: team_repository_path(@repository),
      label_after:
        sanitize_input(
          "<span class=\"repository-share-icon\">#{inventory_shared_status_icon(@repository, current_team)}</span>"
        )
    }
  end

  def check_view_permissions
    current_team_switch(@repository.team) unless @repository.shared_with?(current_team)
    render_403 unless can_read_repository?(@repository)
  end

  def check_create_permissions
    render_403 unless can_create_repositories?(current_team)
  end

  def check_copy_permissions
    render_403 if !can_create_repositories?(current_team) || @repository.shared_with?(current_team)
  end

  def check_manage_permissions
    render_403 unless can_manage_repository?(@repository)
  end

  def check_inventory_integrity_enabled
    render_403 unless RepositoryBase.inventory_integrity_enabled?
  end

  def check_manage_rows_permissions
    render_403 unless RepositoryBase.inventory_integrity_enabled? && can_manage_repository_rows?(@repository)
  end

  def check_archive_permissions
    @repositories.each do |repository|
      return render_403 unless can_archive_repository?(repository)
    end
  end

  def check_enforce_table_state_permissions
    render_403 unless can_manage_repository_enforce_state?(@repository)
  end

  def check_delete_permissions
    render_403 unless can_delete_repository?(@repository)
  end

  def repository_params
    params.require(:repository).permit(:name, :repository_template_id)
  end

  def unique_item_names_params
    params.require(:repository).permit(:enforce_unique_item_names, :unique_item_names_case_sensitive)
  end

  def table_state_params
    params.require(:repository).permit(:enforce_table_state, default_table_state: {})
  end

  def import_params
    params.permit(:file, :file_id, :preview, :can_edit_existing_items,
                  :should_overwrite_with_empty_cells, :preview, mappings: {}).to_h
  end

  def repository_response(message)
    respond_to do |format|
      format.html do
        flash[:alert] = message
        redirect_back(fallback_location: root_path)
      end
      format.json do
        render json: { message: message },
          status: :unprocessable_entity
      end
    end
  end

  def log_activity(type_of, message_items = {})
    if @repository.present?
      message_items = { repository: @repository.id }.merge(message_items)

      Activities::CreateActivityService
        .call(activity_type: type_of,
              owner: current_user,
              subject: @repository,
              team: @repository.team,
              message_items: message_items)
    else
      Activities::CreateActivityService
        .call(activity_type: type_of,
              owner: current_user,
              subject: @current_team,
              team: @current_team,
              message_items: message_items)
    end
  end

  def set_breadcrumbs_items
    @breadcrumbs_items = []
    archived_branch = @repository&.archived? || (!@repository && params[:view_mode] == 'archived')

    @breadcrumbs_items.push({
                              label: t('breadcrumbs.inventories'),
                              url: archived_branch ? repositories_path(view_mode: 'archived') : repositories_path,
                              archived: archived_branch
                            })

    if @repository
      @breadcrumbs_items.push({
                                label: @repository.name,
                                url: repository_path(@repository),
                                archived: archived_branch
                              })
    end

    @breadcrumbs_items.each do |item|
      item[:label] = "(A) #{item[:label]}" if item[:archived]
    end
  end

  def validate_file_type
    render json: { message: 'Invalid file type' }, status: :bad_request unless %w(csv xlsx).include?(params[:file_type])
  end

  def update_user_export_file_type
    state = current_user.user_settings.find_or_initialize_by(key: 'repository_export_file_type')
    state.update!(value: params[:file_type])
  end
end
