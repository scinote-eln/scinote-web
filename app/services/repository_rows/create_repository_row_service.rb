# frozen_string_literal: true

module RepositoryRows
  class CreateRepositoryRowService
    extend Service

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

      ActiveRecord::Base.transaction do
        @repository_row = @repository.repository_rows.new(params[:repository_row])
        @repository_row.last_modified_by = @user
        @repository_row.created_by = @user
        @repository_row.my_module = @my_module if @my_module && params[:is_output]
        @repository_row.save!

        params[:repository_cells]&.each do |column_id, value|
          column = @repository.repository_columns.find_by(id: column_id)
          next if !column || value.blank?

          RepositoryCell.create_with_value!(@repository_row, column, value, @user)
        end

        log_activities
        assign_to_my_module if @my_module
      rescue ActiveRecord::RecordInvalid => e
        @errors[e.record.class.name.underscore] = e.record.errors.full_messages
        @errors[:name] = e.record.errors.messages_for(:name) if e.record.is_a?(RepositoryRow) && e.record.errors.key?(:name)
        if e.record.is_a?(RepositoryTextValue) && e.record.not_unique_error?
          @errors[:unique_cells] = { e.record.repository_cell.repository_column_id => e.record.errors.messages_for(:data) }
        end
        raise ActiveRecord::Rollback
      end

      self
    end

    def succeed?
      @errors.none?
    end

    private

    def log_activities
      Activities::CreateActivityService.call(activity_type: :create_item_inventory,
                                             owner: @user,
                                             subject: @repository_row,
                                             team: @repository.team,
                                             message_items: { repository_row: @repository_row.id,
                                                              repository: @repository.id })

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

      params[:repository_cells]&.find { |column_id, value| column_id.to_i == stock_column.id && value.present? }&.last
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
      missing = MandatoryCellsValidator.call(repository: @repository, cells: @params[:repository_cells])
      return true if missing.empty?

      @errors[:repository_cells] = missing.to_h do |column|
        [column.id, [I18n.t('repositories.mandatory_column.missing_value', column: column.name)]]
      end
      false
    end
  end
end
