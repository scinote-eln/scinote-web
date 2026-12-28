# frozen_string_literal: true

module Api
  module V1
    module Entities
      # Only inventories owned by the user's teams are listed, inventories shared from other teams are skipped.
      class InventoriesController < BaseController
        private

        def readable_records
          # readable_by_user also matches inventories shared into the user's teams, the team condition skips them
          Repository.where(team: teams).readable_by_user(current_user, teams)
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
