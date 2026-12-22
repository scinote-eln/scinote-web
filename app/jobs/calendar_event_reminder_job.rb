# frozen_string_literal: true

class CalendarEventReminderJob < ApplicationJob
  REMINDER_WINDOW = 24.hours
  # Buffer covers missed runs up to 2x the default scheduler interval
  BUFFER = 2.hours

  queue_as :default

  def perform
    NewRelic::Agent.ignore_transaction

    @now = DateTime.current
    remind_single_events
    remind_recurring_events
  end

  private

  def reminder_events
    CalendarEvent.active.with_active_repository_rows.where(event_type: :equipment_booking)
  end

  def remind_single_events
    reminder_events
      .where(reminder_sent: false)
      .where("COALESCE(calendar_events.frequency, 'ONCE') = 'ONCE'")
      .where('COALESCE(calendar_events.start_datetime, calendar_events.start_date) > ?', @now - BUFFER)
      .where('COALESCE(calendar_events.start_datetime, calendar_events.start_date) <= ?', @now + REMINDER_WINDOW)
      .find_each do |event|
        send_reminder(event, start_date: event.start_date, start_datetime: event.start_datetime)
      end
  end

  def remind_recurring_events
    reminder_events
      .where("COALESCE(calendar_events.frequency, 'ONCE') <> 'ONCE'")
      .where('COALESCE(calendar_events.start_datetime, calendar_events.start_date) <= ?', @now + REMINDER_WINDOW)
      .where('calendar_events.repeat_until IS NULL OR calendar_events.repeat_until >= ?', (@now - BUFFER).to_date)
      .find_each do |event|
        next if event.series_ended?(@now - BUFFER)

        after = [event.last_reminded_occurrence_at, @now - BUFFER].compact.max
        event.occurrences_between(after, @now + REMINDER_WINDOW).select { |occurrence| occurrence.in_time_zone('UTC') > after }.each do |occurrence|
          send_reminder(event,
                        start_date: event.full_day? ? occurrence.to_date : nil,
                        start_datetime: event.full_day? ? nil : occurrence)
        end
      rescue StandardError => e
        Rails.logger.error("CalendarEventReminderJob: event #{event.id} failed: #{e.class} #{e.message}")
      end
  end

  def send_reminder(event, start_date:, start_datetime:)
    subjects = event.subjects
    # we need to store some params in case of deleted events
    EquipmentBookingReminderNotification.send_notifications(
      {
        calendar_event_id: event.id,
        name: event.name,
        start_date: start_date,
        start_datetime: start_datetime,
        repository_row_ids: subjects.map(&:id),
        repository_row_names: subjects.map(&:name)
      }
    )

    return unless event.recurring?

    event.update_column(:last_reminded_occurrence_at, (start_datetime || start_date).in_time_zone('UTC'))
  end
end
