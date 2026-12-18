# frozen_string_literal: true

module CalendarEventSearchHelper
  private

  def calendar_event_repository_rows(event)
    event.subjects.grep(RepositoryRow)
  end

  def calendar_event_repository(event)
    calendar_event_repository_rows(event).first&.repository
  end

  def calendar_event_formatted_start(event)
    start = I18n.l(event.event_start, format: event.full_day? ? :full_date : :full)
    recurrence = calendar_event_recurrence_label(event)
    recurrence ? "#{start} · #{recurrence}" : start
  end

  def calendar_event_recurrence_label(event)
    return unless event.recurring?

    if event.frequency == 'CUSTOM'
      I18n.t("search.index.recurrence.every_#{event.interval_unit.downcase}", count: [event.interval.to_i, 1].max)
    else
      I18n.t("search.index.recurrence.#{event.frequency.downcase}")
    end
  end

  def calendar_event_search_url(event, user, anchor: nil)
    repository = calendar_event_repository(event)
    return equipment_bookings_path(anchor: anchor) unless repository

    team = repository.shared_with?(user.current_team) ? user.current_team : repository.team
    equipment_bookings_path(team: team.id,
                            repository_id: repository.id,
                            date: event.event_start.to_date.iso8601,
                            anchor: anchor)
  end
end
