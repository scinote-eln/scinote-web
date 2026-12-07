# frozen_string_literal: true

class EquipmentBookingReminderNotification < BaseNotification
  def self.subtype
    :equipment_booking_reminder
  end

  def title
    repository_row_path =
      !subject.subject.is_a?(NonExistantRecord) && # repository_row was not deleted
      repository_path(subject.subject.repository, landing_page: true, row_id: subject.subject.id, anchor: 'schedule-section')

    # recurring events pass the start of the reminded occurrence, the event itself holds the first one only
    occurrence_given = params[:start_date].present? || params[:start_datetime].present?
    start_date = occurrence_given ? params[:start_date] : subject.start_date
    start_datetime = occurrence_given ? params[:start_datetime] : subject.start_datetime

    date_time = I18n.l(start_date || start_datetime, format: :full_date)

    date_time += " #{start_datetime.strftime('%H:%M')}" if start_datetime

    I18n.t(
      'notifications.content.equipment_booking_reminder.message_html',
      event_name: subject.name,
      date_time: date_time,
      repository_row_name:
        repository_row_path ? "<a href=\"#{repository_row_path}\">#{subject.subject.name}</a>" : subject.subject.name
    )
  end

  def subject
    CalendarEvent.find(params[:calendar_event_id])
  rescue ActiveRecord::RecordNotFound
    NonExistantRecord.new(
      params[:name],
      params: {
        start_date: params[:start_date],
        start_datetime: params[:start_datetime],
        subject: RepositoryRow.find_by(id: params[:repository_row_id]) || NonExistantRecord.new(params[:repository_row_name])
      }
    )
  end

  after_deliver do
    # recurring events track the last reminded occurrence instead (see CalendarEventReminderJob)
    event = CalendarEvent.find_by(id: params[:calendar_event_id])
    event.update_column(:reminder_sent, true) if event && !event.recurring?
  end
end
