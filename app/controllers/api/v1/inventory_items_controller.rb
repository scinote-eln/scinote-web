# frozen_string_literal: true

module Api
  module V1
    class InventoryItemsController < BaseController
      before_action :load_team
      before_action :load_inventory
      before_action only: %i(show update destroy) do
        load_inventory_item(:id)
      end
      before_action :check_manage_permissions, only: %i(create update)
      before_action :check_delete_permissions, only: :destroy
      before_action :check_mandatory_columns, only: :create
      before_action :check_mandatory_updated_cells, only: :update

      def index
        items = if params.dig(:filter, :archived).present?
                  archived_filter(@inventory.repository_rows)
                else
                  @inventory.repository_rows.active
                end

        items = timestamps_filter(items)
                .preload(repository_cells: :repository_column)
                .preload(repository_cells: { value: @inventory.cell_preload_includes })

        if params.dig(:filter, :inventory_column)
          items = items.filtered_by_column_value(
            @inventory.repository_columns.find(params[:filter][:inventory_column][:id]),
            params[:filter][:inventory_column][:value]
          )
        end

        items =
          items.page(params.dig(:page, :number))
               .per(params.dig(:page, :size))
               .order(:id)

        render jsonapi: items, each_serializer: InventoryItemSerializer, include: include_params
      end

      def create
        attributes = inventory_item_params.merge(
          created_by: current_user,
          last_modified_by: current_user
        )
        if inventory_cells_params.present?
          inventory_cells_params
            .each { |p| p.require(:attributes).require(%i(column_id value)) }
          item = @inventory.repository_rows.new(attributes)
          item.transaction do
            item.save!
            inventory_cells_params.each do |cell_params|
              cell_attributes = cell_params[:attributes]
              column =
                @inventory.repository_columns.find(cell_attributes[:column_id])
              RepositoryCell.create_with_value!(
                item, column, cell_attributes[:value], current_user
              )
            end
          end
        else
          item = @inventory.repository_rows.create!(attributes)
        end
        render jsonapi: item,
               serializer: InventoryItemSerializer,
               include: :inventory_cells,
               status: :created
      end

      def show
        render jsonapi: @inventory_item,
               serializer: InventoryItemSerializer,
               include: :inventory_cells
      end

      def update
        item_changed = false
        if inventory_cells_params.present?
          inventory_cells_params.each do |p|
            p.require(%i(id attributes))
            p.require(:attributes).require(:value)
          end
          @inventory_item.with_lock do
            inventory_cells_params.each do |cell_params|
              cell = @inventory_item.repository_cells.find(cell_params[:id])
              cell_value = cell_params.dig(:attributes, :value)
              next unless cell.value.data_different?(cell_value)

              cell.value.update_data!(cell_value, current_user)
              item_changed = true
            end
          end
        end
        @inventory_item.attributes = update_inventory_item_params
        item_changed = true if @inventory_item.changed?
        if item_changed
          if @inventory_item.archived_changed?
            @inventory_item.archived? ? @inventory_item.archive(current_user) : @inventory_item.restore(current_user)
          end
          @inventory_item.last_modified_by = current_user
          @inventory_item.save!
          render jsonapi: @inventory_item,
                 serializer: InventoryItemSerializer,
                 include: :inventory_cells
        else
          render body: nil, status: :no_content
        end
      end

      def destroy
        @inventory_item.destroy!
        render body: nil
      end

      private

      def check_manage_permissions
        raise PermissionError.new(RepositoryRow, :manage) unless can_manage_repository_rows?(@inventory)
      end

      def check_delete_permissions
        unless can_delete_repository_rows?(@inventory) && @inventory_item.archived?
          raise PermissionError.new(RepositoryRow, :delete)
        end
      end

      def check_mandatory_columns
        cells = inventory_cells_params.to_a.to_h do |cell|
          [cell.dig(:attributes, :column_id).to_s, cell.dig(:attributes, :value)]
        end
        missing_columns = RepositoryRows::MandatoryCellsValidator.call(repository: @inventory, cells: cells)
        return if missing_columns.empty?

        render_mandatory_errors(missing_columns)
      end

      def check_mandatory_updated_cells
        return if inventory_cells_params.blank?

        cells = @inventory_item.repository_cells.where(id: inventory_cells_params.map { |c| c[:id] })
                               .includes(:repository_column)
                               .index_by { |cell| cell.id.to_s }
        payloads = inventory_cells_params.filter_map do |cell_params|
          cell = cells[cell_params[:id].to_s]
          [cell.repository_column, cell_params.dig(:attributes, :value)] if cell
        end
        missing_columns = RepositoryRows::MandatoryCellsValidator.call(
          repository: @inventory,
          cells: payloads.to_h { |column, value| [column.id, value] },
          columns: payloads.map(&:first)
        )
        return if missing_columns.empty?

        render_mandatory_errors(missing_columns)
      end

      def render_mandatory_errors(missing_columns)
        render json: {
          errors: missing_columns.map do |column|
            { id: request.uuid,
              status: 400,
              title: I18n.t('api.core.errors.inventory_column_mandatory.title'),
              detail: I18n.t('api.core.errors.inventory_column_mandatory.detail', column_name: column.name, id: column.id) }
          end
        }, status: :bad_request
      end

      def inventory_item_params
        raise TypeError unless params.require(:data).require(:type) == 'inventory_items'

        params.require(:data).require(:attributes)
        params.permit(data: { attributes: %i(name archived) })[:data]
      end

      def update_inventory_item_params
        raise IDMismatchError unless params.require(:data).require(:id).to_i == params[:id].to_i

        inventory_item_params[:attributes]
      end

      # Partially implement sideposting draft
      # https://github.com/json-api/json-api/pull/1197
      def inventory_cells_params
        params[:included]&.select { |el| el[:type] == 'inventory_cells' }
      end

      def permitted_includes
        %w(inventory_cells parents children)
      end
    end
  end
end
