# frozen_string_literal: true

module Api
  module V1
    class InventoryColumnsController < BaseController
      before_action :load_team
      before_action :load_inventory
      before_action only: %i(show update destroy) do
        load_inventory_column(:id)
      end
      before_action :check_create_permissions, only: %i(create)
      before_action :check_manage_permissions, only: %i(update)
      before_action :check_delete_permissions, only: %i(destroy)

      def index
        columns = timestamps_filter(@inventory.repository_columns).includes(:repository_list_items)
                                                                  .includes(:repository_status_items)
                                                                  .includes(:repository_checklist_items)
                                                                  .includes(:repository_stock_unit_items)
                                                                  .page(params.dig(:page, :number))
                                                                  .per(params.dig(:page, :size))

        render jsonapi: columns,
               each_serializer: InventoryColumnSerializer,
               hide_list_items: true
      end

      def create
        inventory_column =
          @inventory.repository_columns.create!(inventory_column_params)
        render jsonapi: inventory_column,
               serializer: InventoryColumnSerializer,
               hide_list_items: true,
               status: :created
      end

      def show
        render jsonapi: @inventory_column,
               serializer: InventoryColumnSerializer,
               include: include_params
      end

      def update
        @inventory_column.attributes = update_inventory_column_params
        if @inventory_column.changed? && @inventory_column.save!
          render jsonapi: @inventory_column,
                          serializer: InventoryColumnSerializer,
                          hide_list_items: true
        else
          render body: nil, status: :no_content
        end
      end

      def destroy
        @inventory_column.destroy!
        render body: nil
      end

      private

      def check_manage_permissions
        raise PermissionError.new(RepositoryColumn, :manage) unless can_manage_repository_column?(@inventory_column)
      end

      def check_delete_permissions
        raise PermissionError.new(RepositoryColumn, :delete) unless can_delete_repository_column?(@inventory_column)
      end

      def check_create_permissions
        raise PermissionError.new(RepositoryColumn, :create) unless can_create_repository_columns?(@inventory)
      end

      def inventory_column_params
        raise TypeError unless params.require(:data).require(:type) == 'inventory_columns'

        params.require(:data).require(:attributes)

        attributes = %i(name data_type)
        attributes << :mandatory if RepositoryBase.inventory_integrity_enabled?
        attributes << { metadata: {} }

        new_params = params
                     .permit(data: { attributes: attributes })[:data]
                     .merge(created_by: @current_user)
        if new_params[:attributes][:data_type].present?
          new_params[:attributes][:data_type] =
            Extends::API_REPOSITORY_DATA_TYPE_MAPPINGS
            .key(new_params.dig(:attributes, :data_type))
        end
        if new_params[:attributes].key?(:metadata) && !RepositoryBase.inventory_integrity_enabled?
          new_params[:attributes][:metadata] = skip_uniqueness_changes(new_params[:attributes][:metadata])
        end
        new_params
      end

      def skip_uniqueness_changes(metadata)
        stored = @inventory_column ? @inventory_column.metadata.slice(*RepositoryColumn::UNIQUENESS_METADATA_KEYS) : {}
        metadata.except(*RepositoryColumn::UNIQUENESS_METADATA_KEYS).merge(stored)
      end

      def update_inventory_column_params
        raise IDMismatchError unless params.require(:data).require(:id).to_i == params[:id].to_i

        if inventory_column_params[:attributes].include?(:data_type)
          raise ActiveRecord::RecordInvalid,
                I18n.t('api.core.errors.inventory_column_type.detail')
        end
        inventory_column_params[:attributes]
      end

      def permitted_includes
        %w(
          inventory_list_items
          inventory_checklist_items
          inventory_status_items
          inventory_stock_unit_items
        )
      end
    end
  end
end
