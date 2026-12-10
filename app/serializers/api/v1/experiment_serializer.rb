# frozen_string_literal: true

module Api
  module V1
    class ExperimentSerializer < ActiveModel::Serializer
      type :experiments
      attributes :id, :name, :status, :description, :archived, :started_at, :done_at, :due_date, :start_date
      attribute :read_only_description, if: -> { object.read_only_description }
      attribute :metadata, if: -> { scope && scope[:metadata] == true }

      include TimestampableModel

      link(:self, if: -> { instance_options[:entity_links] }) do
        api_v1_team_project_experiment_url(object.project.team_id, object.project_id, object.id)
      end
    end
  end
end
