# frozen_string_literal: true

module CalendarEvents
  # Upcoming occurrences of the events a user can read, soonest first, one page at a time.
  # A page ends with a cursor (start time and event id of its last occurrence) that the next page starts after.
  class SearchService
    INITIAL_WINDOW = 30.days

    attr_reader :next_cursor

    def initialize(user:, team:, query: nil, cursor: nil, limit: Constants::INFINITE_SCROLL_LIMIT)
      @user = user
      @team = team
      @query = query.presence
      @limit = limit
      @now = Time.current
      @next_cursor = nil

      if cursor.present?
        begin
          cursor_time, cursor_id = cursor.split('_', 2)
          @cursor_start_at = Time.zone.iso8601(cursor_time)
          @cursor_event_id = Integer(cursor_id, 10)
        rescue ArgumentError, TypeError
          @cursor_start_at = @cursor_event_id = nil
        end
      end
    end

    def call
      lower = [@cursor_start_at, @now].compact.max
      horizon_end = lower + Constants::CALENDAR_EVENT_OVERLAP_HORIZON
      window_end = [lower + INITIAL_WINDOW, horizon_end].min
      events = scope.includes(:created_by, :users, :exceptions, calendar_event_subjects: :subject)
      occurrences = []

      loop do
        occurrences = events.datetime_filter(lower - 1.day, window_end + 1.day).flat_map do |event|
          event.occurrences_overlapping(lower, window_end).filter_map do |occurrence, start_at, _end_at|
            next unless @cursor_start_at.nil? ||
                        ([start_at, event.id] <=> [@cursor_start_at, @cursor_event_id]).positive?

            [start_at, event.as_occurrence(occurrence)]
          end
        end
        occurrences.sort_by! { |start_at, event| [start_at, event.id] }
        break if occurrences.size > @limit
        break if window_end >= horizon_end
        break unless later_events?(window_end)

        window_end = [lower + ((window_end - lower) * 2), horizon_end].min
      end

      page = occurrences.first(@limit)
      if occurrences.size > @limit
        last_start, last_event = page.last
        @next_cursor = "#{last_start.utc.iso8601(6)}_#{last_event.id}"
      end

      page.map { |_start, event| event }
    end

    private

    def later_events?(time)
      return true if scope.exists?(['COALESCE(start_datetime, start_date) > ?', time])

      scope.where("COALESCE(frequency, 'ONCE') <> 'ONCE' AND (repeat_until IS NULL OR repeat_until >= ?)", time)
           .find_each.any? { |event| !event.series_ended?(time) }
    end

    def scope
      @scope ||= begin
        base = CalendarEvent.active
                            .equipment_booking
                            .repository_filter(Repository.readable_by_user(@user, @team).active.select(:id))
        if @query
          matching_ids = CalendarEvent.left_joins(:calendar_event_subjects)
                                      .joins("LEFT JOIN repository_rows ON
                                        repository_rows.id = calendar_event_subjects.subject_id AND
                                        calendar_event_subjects.subject_type = 'RepositoryRow'")
                                      .where_attributes_like(
                                        %w(calendar_events.name calendar_events.description repository_rows.name), @query
                                      )
                                      .select(:id)
          base.where(id: matching_ids)
        else
          base
        end
      end
    end
  end
end
