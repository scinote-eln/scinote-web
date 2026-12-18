# frozen_string_literal: true

module CalendarEvents
  class FindOverlappingSubjectsService
    extend Service

    # event: the (unsaved) event being created or updated
    # subjects: the subjects to check for conflicting bookings
    # exclude_series_id: id of the event (series) being edited, so it does not overlap with itself
    def initialize(event:, subjects:, exclude_series_id: nil)
      @subjects = subjects
      @exclude_series_id = exclude_series_id
      @window_start = Time.current
      @requested_ranges = event.occurrence_ranges_between(@window_start, @window_start + Constants::CALENDAR_EVENT_OVERLAP_HORIZON)
    end

    def call
      return [] if @requested_ranges.empty? || @subjects.empty?

      window_end = @requested_ranges.map(&:last).max
      subject_ids_to_check = @subjects.to_set(&:id)
      overlapping_subject_ids = Set.new

      events = CalendarEvent.active
                            .repository_rows_filter(@subjects.map(&:id))
                            .datetime_filter(@window_start - 1.day, window_end + 1.day) # widened for full-day events
                            .includes(:exceptions, :calendar_event_subjects)
      events = events.where.not(id: @exclude_series_id).where('calendar_events.recurring_event_id IS DISTINCT FROM ?', @exclude_series_id) if @exclude_series_id

      events.find_each do |existing_event|
        shared_subject_ids = existing_event.calendar_event_subjects.map(&:subject_id).select do |id|
          subject_ids_to_check.include?(id)
        end
        next if shared_subject_ids.empty?
        next unless ranges_overlap?(existing_event.occurrence_ranges_between(@window_start, window_end))

        overlapping_subject_ids.merge(shared_subject_ids)
        subject_ids_to_check.subtract(shared_subject_ids)
        break if subject_ids_to_check.empty?
      end

      @subjects.select { |subject| overlapping_subject_ids.include?(subject.id) }
    end

    private

    def ranges_overlap?(existing_ranges)
      i = j = 0
      while i < existing_ranges.size && j < @requested_ranges.size
        existing_start, existing_end = existing_ranges[i]
        requested_start, requested_end = @requested_ranges[j]
        return true if existing_start < requested_end && requested_start < existing_end

        existing_end <= requested_end ? i += 1 : j += 1
      end
      false
    end
  end
end
