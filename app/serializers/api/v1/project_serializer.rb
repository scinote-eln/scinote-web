# frozen_string_literal: true

module Api
  module V1
    class ProjectSerializer < ActiveModel::Serializer
      type :projects
      attributes :name, :status, :visibility, :archived, :started_at, :done_at, :start_date, :due_date, :description
      attribute :read_only_description, if: -> { object.read_only_description }
      attribute :metadata, if: -> { scope && scope[:metadata] == true }

      belongs_to :project_folder, serializer: ProjectFolderSerializer
      belongs_to :supervised_by, serializer: UserSerializer
      has_many :project_comments, key: :comments, serializer: CommentSerializer

      include TimestampableModel

      link(:self, if: -> { instance_options[:entity_links] }) do
        api_v1_team_project_url(object.team_id, object.id)
      end

      def visibility
        object.team_assignments.any? ? 'visible' : 'hidden'
      end
    end
  end
end
