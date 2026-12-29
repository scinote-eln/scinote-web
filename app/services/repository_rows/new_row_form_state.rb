# frozen_string_literal: true

module RepositoryRows
  # Initial state of the "new item" form: column definitions and, when duplicating, the prefilled row.
  # The cells, name and errors offered for a duplicate come from the same rules that
  # DuplicateRepositoryRowService applies on submit.
  class NewRowFormState
    include RepositoryColumnsHelper
    include RepositoryDatatableHelper

    attr_reader :current_user

    def initialize(repository:, user:, can_manage_stock:, row_to_duplicate: nil)
      @repository = repository
      @current_user = user
      @can_manage_stock = can_manage_stock
      @row_to_duplicate = row_to_duplicate
    end

    def as_json(*)
      json = { column_defs: column_defs, can_manage_stock: @can_manage_stock, unique_item_names: unique_item_names? }
      json[:row_to_duplicate] = duplicated_row if @row_to_duplicate
      json
    end

    private

    def unique_item_names?
      @repository.is_a?(Repository) && @repository.enforce_unique_item_names?
    end

    def column_defs
      columns = repository_columns_ordered_by_state(@repository)
      # One query per item type instead of one per column in RepositoryColumnSerializer#column_items and stock_unit_items.
      ActiveRecord::Associations::Preloader.new(
        records: columns,
        associations: %i(repository_list_items repository_checklist_items repository_status_items repository_stock_unit_items)
      ).call

      columns.map do |column|
        column_def = RepositoryColumnSerializer.new(column).as_json.merge(id: column.id)
        column_def[:column_items] = stock_unit_items(column) if column.data_type == 'RepositoryStockValue'
        column_def
      end
    end

    def duplicated_row
      cells = DuplicateRepositoryRowService.copyable_cells(@row_to_duplicate).preload(:repository_column, :value)

      {
        name: DuplicateValidationService.duplicate_name(@repository, @row_to_duplicate.name),
        cells: cells.to_h do |cell|
          [cell.repository_column_id, serialize_repository_cell_value(cell, @repository.team, @repository)]
        end,
        stock: duplicated_stock,
        errors: DuplicateValidationService.new(@repository, [@row_to_duplicate]).unique_errors
      }
    end

    def duplicated_stock
      return unless @can_manage_stock

      stock_value = @row_to_duplicate.repository_stock_value
      return unless stock_value

      {
        column_id: @repository.repository_stock_column.id,
        cell: serialize_repository_cell_value(@row_to_duplicate.repository_stock_cell, @repository.team, @repository),
        draft: {
          amount: stock_value.amount.to_f,
          unit_item_id: stock_value.repository_stock_unit_item_id,
          low_stock_threshold: stock_value.low_stock_threshold&.to_f
        }
      }
    end

    def stock_unit_items(column)
      column.repository_stock_unit_items.map { |item| { id: item.id, label: item.data } }
    end
  end
end
