# frozen_string_literal: true

module Api
  module V1
    module Entities
      # Items are rendered without inventory cells, cells can be fetched through the regular API (self link).
      class InventoryItemsController < BaseController
        private

        def readable_records
          team_scoped(RepositoryRow) do |team|
            RepositoryRow.where(
              repository: team.repositories
                              .where.not(type: SoftLockedRepository.name)
                              .readable_by_user(current_user, team)
            )
          end
        end

        def apply_filters(records)
          records = records.where(repository_id: parse_id_list(Repository, params.dig(:filter, :inventory_id))) if
            params.dig(:filter, :inventory_id).present?
          records = archived_filter(records)
          timestamps_filter(query_filter(name_filter(records)))
            .preload(:repository, :parent_repository_rows, :child_repository_rows)
        end

        def serializer
          InventoryItemSerializer
        end

        def serializer_options
          super.merge(show_repository: true, without_cells: true)
        end
      end
    end
  end
end
