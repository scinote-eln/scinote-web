# frozen_string_literal: true

module GlobalSearch
  class CalendarEventSerializer < ActiveModel::Serializer
    include Rails.application.routes.url_helpers
    include CalendarEventSearchHelper

    attributes :id, :name, :items, :start_at, :repository, :team, :url

    def items
      calendar_event_repository_rows(object).map(&:name).join(', ')
    end

    def start_at
      calendar_event_formatted_start(object)
    end

    def repository
      repository = calendar_event_repository(object)
      return unless repository

      {
        name: repository.name,
        url: repository_path(repository)
      }
    end

    def team
      repository = calendar_event_repository(object)
      team = repository&.shared_with?(current_user.current_team) ? current_user.current_team : (repository&.team || object.team)
      {
        name: team.name,
        url: dashboard_path(team: team)
      }
    end

    def url
      calendar_event_search_url(object, current_user)
    end
  end
end
