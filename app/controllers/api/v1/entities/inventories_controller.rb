# frozen_string_literal: true

module Api
  module V1
    module Entities
      # Only inventories owned by the user's teams are listed, shared and locked inventories are skipped.
      class InventoriesController < BaseController
        private

        def readable_records
          team_scoped(Repository) do |team|
            team.repositories.where.not(type: SoftLockedRepository.name).readable_by_user(current_user, team)
          end
        end

        def apply_filters(records)
          records = archived_filter(records)
          timestamps_filter(query_filter(name_filter(records))).preload(:created_by)
        end

        def serializer
          InventorySerializer
        end

        def permitted_includes
          %w(created_by)
        end
      end
    end
  end
end
