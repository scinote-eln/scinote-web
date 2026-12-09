# frozen_string_literal: true

class EquipmentBookingReminderNotification < BaseNotification
  def self.subtype
    :equipment_booking_reminder
  end

  def title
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
      repository_row_name: repository_rows_html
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
        subjects: stored_subjects
      }
    )
  end

  after_deliver do
    # recurring events track the last reminded occurrence instead (see CalendarEventReminderJob)
    event = CalendarEvent.find_by(id: params[:calendar_event_id])
    event.update_column(:reminder_sent, true) if event && !event.recurring?
  end

  private

  def subjects
    subject.subjects
  end

  def repository_rows_html
    subjects.map do |repository_row|
      name = ERB::Util.html_escape(repository_row.name)
      next name if repository_row.is_a?(NonExistantRecord) # repository_row was deleted

      path = repository_path(repository_row.repository, landing_page: true, row_id: repository_row.id, anchor: 'schedule-section')
      "<a href=\"#{path}\">#{name}</a>"
    end.join(', ')
  end

  def stored_subjects
    ids = Array(params[:repository_row_ids].presence || params[:repository_row_id])
    names = Array(params[:repository_row_names].presence || params[:repository_row_name])
    existing = RepositoryRow.where(id: ids.compact).index_by(&:id)

    names.each_with_index.map do |name, index|
      existing[ids[index].to_i] || NonExistantRecord.new(name)
    end
  end
end
