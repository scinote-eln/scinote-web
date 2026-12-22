# frozen_string_literal: true

module CalendarEvents
  # Updates an event, or for a recurring event the occurrences selected by scope:
  #   'this'      - only the opened occurrence, stored as an exception of the series
  #   'following' - the opened occurrence and every later one, split off into a new series
  #   'all'       - the whole series
  class UpdateService
    extend Service

    SCOPES = %w(this following all).freeze

    def initialize(event:, params:, subjects:, scope: nil, occurrence_start_at: nil)
      @event = event
      @params = params.to_h.with_indifferent_access
      @subjects = subjects
      @scope = scope.to_s
      @occurrence_start_at = occurrence_start_at
    end

    def call
      ActiveRecord::Base.transaction do
        unless series_scope?
          @event.assign_attributes(@params)
          next save_with_subjects!(@event)
        end

        load_occurrence!(lock: true)

        case @scope
        when 'this' then update_this!
        when 'following' then update_following!
        when 'all' then update_all!
        end
      end
    end

    def preview
      event = if series_scope?
                load_occurrence!(lock: false)

                case @scope
                when 'this'
                  source = @opened_exception || @series
                  attributes = source.copyable_attributes.except(*CalendarEvent::RULE_ATTRIBUTES).with_indifferent_access
                  attributes.merge!(@series.dates_at(@occurrence_key)) unless @opened_exception
                  attributes.merge!(@params.slice(*CalendarEvent::DATE_ATTRIBUTES)) if submitted_dates
                  CalendarEvent.new(attributes.merge!(detail_params, frequency: 'ONCE'))
                when 'following'
                  if @series.first_occurrence?(@occurrence_key)
                    build_all_preview(@series.exceptions.where(original_start_at: ...@occurrence_key))
                  else
                    build_following_series
                  end
                when 'all'
                  build_all_preview(@series.exceptions)
                end
              else
                CalendarEvent.new(@event.copyable_attributes.merge(@params)).tap do |single_event|
                  single_event.excluded_occurrence_starts = @event.exceptions.pluck(:original_start_at)
                end
              end

      event.sync_subjects!(@subjects) if @subjects
      event
    end

    private

    def series_scope?
      return false unless @scope.present? && @event.part_of_series?
      raise ArgumentError, "Invalid scope: #{@scope}" unless SCOPES.include?(@scope)

      true
    end

    def load_occurrence!(lock:)
      @opened_exception = @event if @event.recurring_event_id?
      @series, @occurrence_key = @event.locate_occurrence!(@occurrence_start_at, lock: lock)
    end

    def update_this!
      exception = @opened_exception || @series.exception_at(@occurrence_key)
      attributes = detail_params.merge(cancelled: false)
      attributes.merge!(@params.slice(*CalendarEvent::DATE_ATTRIBUTES)) if submitted_dates
      exception.assign_attributes(attributes)
      save_with_subjects!(exception)
    end

    def update_following!
      @series.exceptions.where(original_start_at: @occurrence_key..).destroy_all
      return update_all! if @series.first_occurrence?(@occurrence_key)

      following_series = build_following_series
      @series.truncate_before!(@occurrence_key)
      save_with_subjects!(following_series)
    end

    def update_all!
      original_rule = comparable_rule(@series)
      @series.assign_attributes(whole_series_attributes)
      rule_changed = comparable_rule(@series) != original_rule
      save_with_subjects!(@series)
      @opened_exception&.destroy!

      if rule_changed
        @series.exceptions.destroy_all
        return @series
      end

      @series.exceptions.where(cancelled: true).destroy_all

      shift = start_shift
      if shift&.nonzero?
        @series.exceptions.order(original_start_at: shift.positive? ? :desc : :asc).each do |exception|
          exception.update_column(:original_start_at, @series.occurrence_key(exception.original_start_at + shift))
        end
      end

      @series
    end

    def build_all_preview(exceptions)
      series = @series.build_series_copy
      series.assign_attributes(whole_series_attributes)
      return series if comparable_rule(series) != comparable_rule(@series)

      kept_exceptions = exceptions.where(cancelled: false)
      kept_exceptions = kept_exceptions.where.not(id: @opened_exception.id) if @opened_exception
      shift = start_shift || 0
      series.excluded_occurrence_starts = kept_exceptions.pluck(:original_start_at).map { |start| start + shift }
      series
    end

    def build_following_series
      following_series = @series.build_series_copy
      following_series.assign_attributes(
        series_params.merge(@series.dates_at(@occurrence_key), shifted_dates(@occurrence_key))
      )

      # Keep the total number of occurrences when the rule was not changed
      if following_series.repeat_count && following_series.recurrence_rule == @series.recurrence_rule
        following_series.repeat_count -= @series.occurrences_before(@occurrence_key).size
      end
      following_series
    end

    def whole_series_attributes
      series_params.merge(shifted_dates(@series.occurrence_key(@series.event_start)))
    end

    def detail_params
      @params.except(*CalendarEvent::DATE_ATTRIBUTES, *CalendarEvent::RULE_ATTRIBUTES)
    end

    def series_params
      return detail_params if @opened_exception

      detail_params.merge(@params.slice(*CalendarEvent::RULE_ATTRIBUTES))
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

    def start_shift
      return unless submitted_dates

      opened_start = @opened_exception&.then { |exception| exception.occurrence_key(exception.event_start) }
      submitted_dates.first - (opened_start || @occurrence_key)
    end

    def shifted_dates(occurrence_start)
      return {} unless submitted_dates

      submitted_start, submitted_end = submitted_dates
      new_start = occurrence_start + start_shift
      new_end = new_start + (submitted_end - submitted_start)

      if @params[:start_date].present? && @params[:end_date].present?
        { start_date: new_start.to_date, end_date: new_end.to_date, start_datetime: nil, end_datetime: nil }
      else
        { start_datetime: new_start, end_datetime: new_end, start_date: nil, end_date: nil }
      end
    end

    def comparable_rule(event)
      event.recurrence_rule.merge('repeat_until' => event.repeat_until&.to_date)
    end

    def save_with_subjects!(event)
      event.sync_subjects!(@subjects) if @subjects
      event.save!
      event
    end
  end
end
