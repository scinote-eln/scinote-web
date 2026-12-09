# frozen_string_literal: true

class CalendarEventSubject < ApplicationRecord
  belongs_to :calendar_event, inverse_of: :calendar_event_subjects
  belongs_to :subject, polymorphic: true

  validates :subject_id, uniqueness: { scope: %i(calendar_event_id subject_type) }

  after_destroy :destroy_orphaned_calendar_event

  scope :with_active_repository_row, lambda {
    joins("INNER JOIN repository_rows ON
      repository_rows.id = calendar_event_subjects.subject_id AND
      calendar_event_subjects.subject_type = 'RepositoryRow' AND
      repository_rows.archived = false
      INNER JOIN repositories ON
      repositories.id = repository_rows.repository_id AND
      repositories.archived = false")
  }

  def self.unassign_from_shared_events!(subject)
    own = where(subject: subject)
    shared_event_ids = where(calendar_event_id: own.select(:calendar_event_id))
                       .where.not(id: own.select(:id))
                       .select(:calendar_event_id)

    own.where(calendar_event_id: shared_event_ids).destroy_all
  end

  private

  def destroy_orphaned_calendar_event
    return if destroyed_by_association&.active_record == CalendarEvent

    event = CalendarEvent.find_by(id: calendar_event_id)
    event.destroy! if event && !event.calendar_event_subjects.exists?
  end
end
