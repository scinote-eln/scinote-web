# frozen_string_literal: true

class QuickSearchSerializer < ActiveModel::Serializer
  include Rails.application.routes.url_helpers
  include BreadcrumbsHelper
  include CalendarEventSearchHelper

  attributes :updated_at, :archived, :breadcrumbs, :code
  attribute :event_details, if: -> { object.is_a?(CalendarEvent) }

  def archived
    @object.respond_to?(:archived_branch?) ? @object.archived_branch? : @object.archived?
  rescue StandardError
    false
  end

  def code
    @object.code if @object.respond_to?(:code)
  end

  def updated_at
    I18n.l(@object.updated_at, format: :full_date)
  end

  def breadcrumbs
    return calendar_event_breadcrumbs if @object.is_a?(CalendarEvent)

    generate_breadcrumbs(@object, [])
  end

  def event_details
    {
      start_at: calendar_event_formatted_start(@object),
      items: calendar_event_repository_rows(@object).map(&:name)
    }
  end

  private

  def calendar_event_breadcrumbs
    repository = calendar_event_repository(@object)
    parents = repository ? generate_breadcrumbs(repository, []) : []
    parents + [{ name: @object.name, url: calendar_event_search_url(@object, current_user) }]
  end
end
