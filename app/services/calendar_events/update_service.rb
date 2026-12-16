# frozen_string_literal: true

module CalendarEvents
  class UpdateService
    extend Service

    def initialize(event:, params:, subjects:, scope: nil, occurrence_start_at: nil)
      @event = event
      @params = params.to_h.with_indifferent_access
      @subjects = subjects
      @scope = scope.to_s
      @occurrence_start_at = occurrence_start_at
    end

    def call
      ActiveRecord::Base.transaction do
        unless @scope.present? && @event.part_of_series?
          @event.assign_attributes(@params)
          next save_with_subjects!(@event)
        end

        @override = @event if @event.recurring_event_id?
        @series, @key = @event.locate_occurrence!(@occurrence_start_at)

        case @scope
        when 'this' then update_occurrence!
        when 'following' then update_following!
        when 'all' then update_all!
        else raise ArgumentError, "Invalid scope: #{@scope}"
        end
      end
    end

    private

    def update_occurrence!
      exception = @override || @series.exception_at(@key)
      attributes = editable_params.merge(cancelled: false)
      attributes.merge!(@params.slice(*CalendarEvent::DATE_ATTRIBUTES)) if submitted_dates
      exception.assign_attributes(attributes)
      save_with_subjects!(exception)
    end

    def update_following!
      @series.exceptions.where(original_start_at: @key..).destroy_all
      return update_all! if @series.first_occurrence?(@key)

      new_series = @series.build_series_copy
      new_series.assign_attributes(series_params.merge(@series.dates_at(@key), shifted_dates(@key)))

      # Keep the total number of occurrences when the rule was not changed
      same_rule = new_series.recurrence_rule == @series.recurrence_rule
      new_series.repeat_count -= @series.occurrences_before(@key).size if same_rule && new_series.repeat_count

      @series.truncate_before!(@key)
      save_with_subjects!(new_series)
    end

    def update_all!
      previous_rule = comparable_rule(@series)
      @series.assign_attributes(series_params.merge(shifted_dates(@series.occurrence_key(@series.event_start))))
      rule_changed = comparable_rule(@series) != previous_rule
      save_with_subjects!(@series)

      @override&.destroy!
      return @series.tap { @series.exceptions.destroy_all } if rule_changed

      @series.exceptions.where(cancelled: true).destroy_all

      delta = date_delta
      if delta&.nonzero?
        # Move overrides along with the series, ordered so that shifted keys never collide with unshifted ones
        @series.exceptions.order(original_start_at: delta.positive? ? :desc : :asc).each do |exception|
          exception.update_column(:original_start_at, @series.occurrence_key(exception.original_start_at + delta))
        end
      end

      @series
    end

    def editable_params
      @params.except(*CalendarEvent::DATE_ATTRIBUTES, *CalendarEvent::RULE_ATTRIBUTES)
    end

    # The form sends repeat_until as a local date, so compare it by date rather than by stored time
    def comparable_rule(event)
      event.recurrence_rule.merge('repeat_until' => event.repeat_until&.to_date)
    end

    def series_params
      @override ? editable_params : editable_params.merge(@params.slice(*CalendarEvent::RULE_ATTRIBUTES))
    end

    def submitted_dates
      return @submitted_dates if defined?(@submitted_dates)

      dates = if @params[:start_date].present? && @params[:end_date].present?
                @params.values_at(:start_date, :end_date).map do |value|
                  date = Date.parse(value.to_s)
                  Time.utc(date.year, date.month, date.day)
                end
              else
                @params.values_at(:start_datetime, :end_datetime).map { |value| Time.zone.parse(value.to_s)&.utc }
              end
      @submitted_dates = dates.all? ? dates : nil
    rescue ArgumentError, TypeError
      @submitted_dates = nil
    end

    # How far the submitted start moves the opened occurrence, nil when no dates were submitted
    def date_delta
      return unless submitted_dates

      reference_start = @override ? @override.occurrence_key(@override.event_start) : @key
      submitted_dates.first - reference_start
    end

    # Dates of the occurrence starting at base_start after applying the submitted change
    def shifted_dates(base_start)
      return {} unless submitted_dates

      start, finish = submitted_dates
      new_start = base_start + date_delta

      if @params[:start_date].present? && @params[:end_date].present?
        start_date = new_start.to_date
        { start_date: start_date, end_date: start_date + (finish.to_date - start.to_date).to_i.days,
          start_datetime: nil, end_datetime: nil }
      else
        { start_datetime: new_start, end_datetime: new_start + (finish - start), start_date: nil, end_date: nil }
      end
    end

    def save_with_subjects!(record)
      record.sync_subjects!(@subjects) if @subjects
      record.save!
      record
    end
  end
end
