# frozen_string_literal: true

module Api
  module V1
    class InventoryItemSerializer < ActiveModel::Serializer
      type :inventory_items
      attributes :name, :archived, :archived_on
      has_many :repository_cells, key: :inventory_cells,
                                  serializer: InventoryCellSerializer,
                                  class_name: 'RepositoryCell',
                                  unless: -> { instance_options[:without_cells] || object.repository_cells.blank? }
      belongs_to :repository, key: :inventory,
                              serializer: InventorySerializer,
                              class_name: 'Repository',
                              if: -> { instance_options[:show_repository] }
      has_many :parent_repository_rows, key: :parents,
                                        serializer: Api::V1::ConnectedInventoryItemSerializer
      has_many :child_repository_rows, key: :children,
                                       serializer: Api::V1::ConnectedInventoryItemSerializer

      include TimestampableModel

      link(:self, if: -> { instance_options[:entity_links] }) do
        api_v1_team_inventory_item_url(object.repository.team_id, object.repository_id, object.id)
      end
    end
  end
end
