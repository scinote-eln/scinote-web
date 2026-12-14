# frozen_string_literal: true

module RepositoryRows
  class CreateRepositoryRowService
    extend Service

    UNIQUE_NAME_INDEX = 'index_repository_rows_on_unique_name'
    UNIQUE_TEXT_VALUE_INDEX = 'index_repository_text_values_on_unique_data'

    attr_reader :repository, :params, :errors, :repository_row

    def initialize(repository:, user:, params:, my_module: nil)
      @repository = repository
      @user = user
      @params = params
      @errors = {}
      @repository_row = nil
      @my_module = my_module
    end

    def call
      return self unless valid?

      ActiveRecord::Base.transaction do |transaction|
        transaction.after_rollback { cleanup_after_rollback }

        @repository_row = @repository.repository_rows.new(params[:repository_row])
        @repository_row.last_modified_by = @user
        @repository_row.created_by = @user
        @repository_row.my_module = @my_module if @my_module && params[:is_output]
        @repository_row.save!

        provided_cells.each do |column_id, value|
          column = @repository.repository_columns.find_by(id: column_id)
          next if !column || value.blank?

          writing_cell_of(column) { RepositoryCell.create_with_value!(@repository_row, column, value, @user) }
        end
        create_additional_cells

        log_activities
        assign_to_my_module if @my_module
      rescue ActiveRecord::RecordInvalid => e
        collect_errors(e.record)
        raise ActiveRecord::Rollback
      rescue ActiveRecord::RecordNotUnique => e
        # A concurrent request saved the same name or unique value after our validation passed.
        collect_not_unique_error(e)
        raise ActiveRecord::Rollback
      end

      self
    end

    def succeed?
      @errors.none?
    end

    private

    # Hooks for subclasses (see DuplicateRepositoryRowService).

    # Cells created after the provided ones, inside the same transaction.
    def create_additional_cells; end

    # Row whose existing values count as filled when checking mandatory columns.
    def mandatory_values_row; end

    # Cleans up side effects a rollback does not undo (e.g. uploaded files).
    def cleanup_after_rollback; end

    def log_item_activity
      Activities::CreateActivityService.call(activity_type: :create_item_inventory,
                                             owner: @user,
                                             subject: @repository_row,
                                             team: @repository.team,
                                             message_items: { repository_row: @repository_row.id,
                                                              repository: @repository.id })
    end

    def provided_cells
      @provided_cells ||= (params[:repository_cells] || {}).to_h.stringify_keys
    end

    # Remembers the column being written, so a unique index violation can be reported on it.
    # Not cleared on failure: the error is handled after the block exits.
    def writing_cell_of(column)
      @writing_column = column
      result = yield
      @writing_column = nil
      result
    end

    def collect_not_unique_error(error)
      case violated_constraint(error)
      when UNIQUE_NAME_INDEX
        @errors[:name] = [I18n.t('activerecord.errors.models.repository_row.attributes.name.not_unique')]
      when UNIQUE_TEXT_VALUE_INDEX
        raise error unless @writing_column

        @errors[:unique_cells] = {
          @writing_column.id => [I18n.t('activerecord.errors.models.repository_text_value.attributes.data.not_unique')]
        }
      else
        raise error
      end
    end

    def violated_constraint(error)
      pg_error = error.cause
      return unless pg_error.respond_to?(:result) && pg_error.result

      pg_error.result.error_field(PG::Result::PG_DIAG_CONSTRAINT_NAME)
    end

    def collect_errors(record)
      @errors[record.class.name.underscore] = record.errors.full_messages
      @errors[:name] = record.errors.messages_for(:name) if record.is_a?(RepositoryRow) && record.errors.key?(:name)
      return unless record.is_a?(RepositoryTextValue) && record.not_unique_error?

      @errors[:unique_cells] = { record.repository_cell.repository_column_id => record.errors.messages_for(:data) }
    end

    def log_activities
      log_item_activity

      payload = stock_payload
      return unless payload

      stock_value = @repository_row.repository_stock_value
      Activities::CreateActivityService.call(activity_type: :inventory_item_stock_set,
                                             owner: @user,
                                             subject: @repository,
                                             team: @repository.team,
                                             message_items: {
                                               repository: @repository.id,
                                               repository_row: @repository_row.id,
                                               change_amount: stock_value.amount,
                                               unit: stock_value.repository_stock_unit_item&.data,
                                               new_amount: stock_value.amount,
                                               comment: payload[:comment]
                                             })
    end

    def stock_payload
      stock_column = @repository.repository_stock_column
      return unless stock_column

      provided_cells[stock_column.id.to_s].presence
    end

    def assign_to_my_module
      assign = RepositoryRows::MyModuleAssignUnassignService.call(
        my_module: @my_module,
        repository: @repository,
        user: @user,
        params: { rows_to_assign: [@repository_row.id] }
      )
      return if assign.succeed?

      @errors.merge!(assign.errors)
      raise ActiveRecord::Rollback
    end

    def valid?
      unless @user && @repository && @params
        @errors[:invalid_arguments] =
          { 'repository': @repository,
            'params': @params,
            'user': @user }
          .map do |key, value|
            I18n.t('repositories.multiple_share_service.invalid_arguments', key: key.capitalize) if value.nil?
          end.compact
        return false
      end

      validate_mandatory_cells
    end

    def validate_mandatory_cells
      missing = MandatoryCellsValidator.call(repository: @repository, cells: provided_cells,
                                             existing_row: mandatory_values_row)
      return true if missing.empty?

      @errors[:repository_cells] = missing.to_h do |column|
        [column.id, [I18n.t('repositories.mandatory_column.missing_value', column: column.name)]]
      end
      false
    end
  end
end
