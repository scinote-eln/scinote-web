# frozen_string_literal: true

class CalendarEvent < ApplicationRecord
  include SearchableModel

  DATE_ATTRIBUTES = %w(start_datetime end_datetime start_date end_date).freeze
  RULE_ATTRIBUTES = %w(frequency interval interval_unit repeat_count repeat_until).freeze
  # Columns that belong to one record and are never copied to an exception or a split-off series
  UNCOPIED_ATTRIBUTES = %w(id created_at updated_at recurring_event_id original_start_at
                           cancelled reminder_sent last_reminded_occurrence_at).freeze
  SEARCHABLE_ATTRIBUTES = ['calendar_events.name', 'calendar_events.description', :children].freeze
  
  # Activity types logged when a series is changed with the this / following / all scope
  SCOPED_ACTIVITY_TYPES = {
    update: {
      'this' => :update_booking_event_occurrence,
      'following' => :update_following_booking_events,
      'all' => :update_booking_event_series
    },
    delete: {
      'this' => :delete_booking_event_occurrence,
      'following' => :delete_following_booking_events,
      'all' => :delete_booking_event_series
    },
    add_user: {
      'this' => :add_user_to_booking_event_occurrence,
      'following' => :add_user_to_following_booking_events,
      'all' => :add_user_to_booking_event_series
    },
    remove_user: {
      'this' => :remove_user_from_booking_event_occurrence,
      'following' => :remove_user_from_following_booking_events,
      'all' => :remove_user_from_booking_event_series
    }
  }.freeze

  # Start of the single occurrence this instance stands for when a series is expanded for the calendar
  attr_accessor :occurrence_start
  # Starts of the occurrences an unsaved series skips, as persisted exceptions do for a saved one
  attr_accessor :excluded_occurrence_starts

  belongs_to :team
  belongs_to :created_by, class_name: 'User'
  has_many :calendar_event_participants, inverse_of: :calendar_event, dependent: :destroy
  has_many :users, through: :calendar_event_participants, dependent: :destroy
  has_many :calendar_event_subjects, inverse_of: :calendar_event, dependent: :destroy
  belongs_to :recurring_event, class_name: 'CalendarEvent', optional: true, inverse_of: :exceptions
  has_many :exceptions, class_name: 'CalendarEvent', foreign_key: :recurring_event_id,
                        inverse_of: :recurring_event, dependent: :destroy

  before_save :reset_reminder_sent, if: lambda {
    (%w(start_date start_datetime) + RULE_ATTRIBUTES).any? { |attribute| will_save_change_to_attribute?(attribute) }
  }

  validates :description, length: { maximum: Constants::CALENDAR_EVENT_DESCRIPTION_MAX_LENGTH }
  validates :frequency, inclusion: { in: Constants::CALENDAR_EVENT_FREQUENCIES }, allow_nil: true
  validates :interval, numericality: { only_integer: true, greater_than_or_equal_to: 1,
                                       less_than_or_equal_to: Constants::CALENDAR_EVENT_MAX_INTERVAL },
                       if: :custom_frequency?
  validates :interval_unit, inclusion: { in: Constants::CALENDAR_EVENT_INTERVAL_UNITS }, if: :custom_frequency?
  validates :repeat_count, numericality: { only_integer: true, greater_than_or_equal_to: 1,
                                           less_than_or_equal_to: Constants::CALENDAR_EVENT_MAX_REPEAT_COUNT },
                           allow_nil: true, if: :custom_frequency?
  validate :repeat_until_not_before_start, if: -> { custom_frequency? && repeat_until.present? }
  validate :recurrence_fields_consistent
  validate :subjects_present
  validate :custom_validations
  validates :original_start_at, presence: true, if: :recurring_event_id?
  validate :exception_not_recurring, if: :recurring_event_id?

  enum :event_type, { equipment_booking: 0 }

  scope :repository_rows_filter, lambda { |repository_row_ids|
    where(id: CalendarEventSubject.where(subject_type: 'RepositoryRow', subject_id: repository_row_ids).select(:calendar_event_id))
  }
  scope :with_active_repository_rows, -> { where(id: CalendarEventSubject.with_active_repository_row.select(:calendar_event_id)) }
  scope :repository_filter, lambda { |repository_id|
    where(id: CalendarEventSubject.with_active_repository_row
                                  .where(repository_rows: { repository_id: repository_id })
                                  .select(:calendar_event_id))
  }
  scope :datetime_filter, lambda { |start_time, end_time|
    where(
      "(COALESCE(frequency, 'ONCE') = 'ONCE' AND
          ((start_datetime <= :end_time AND end_datetime >= :start_time) OR
           (start_date <= :end_time AND end_date >= :start_time))) OR
       (COALESCE(frequency, 'ONCE') <> 'ONCE' AND
          COALESCE(start_datetime, start_date) <= :end_time AND
          (repeat_until IS NULL OR repeat_until >= :start_time))",
      start_time: start_time, end_time: end_time
    )
  }
  scope :assigned_users_filter, ->(user_ids) { where(id: CalendarEventParticipant.where(user_id: user_ids).select(:calendar_event_id)) }
  scope :active, -> { where(cancelled: false) }
  scope :event_sub_type_filter, ->(sub_types) { where(event_sub_type: sub_types) }
  scope :searchable, -> { active.where(recurring_event_id: nil) }

  def self.readable_by_user(user, teams = user.teams)
    where(id: CalendarEventSubject.with_active_repository_row
                                  .where(repository_rows: { repository_id: Repository.readable_by_user(user, teams).select(:id) })
                                  .select(:calendar_event_id))
  end

  def self.search(user, _include_archived, query = nil, teams = user.teams, _options = {})
    return none unless Repository.equipment_booking_enabled?

    searchable.readable_by_user(user, teams).where_attributes_like_boolean(SEARCHABLE_ATTRIBUTES, query)
  end

  def self.search_by_search_fields_with_boolean(user, teams = [], query = nil, search_fields = [], options = {})
    return none unless Repository.equipment_booking_enabled?

    searchable.readable_by_user(user, teams)
              .where_attributes_like_boolean(search_fields, query)
              .limit(options[:limit] || Constants::SEARCH_LIMIT)
  end

  def self.where_children_attributes_like(query, _options = {})
    unscoped.where(
      id: CalendarEventSubject.with_active_repository_row
                              .where('trim_html_tags(repository_rows.name) ILIKE ?', "%#{sanitize_sql_like(query.to_s)}%")
                              .select(:calendar_event_id)
    )
  end

  def self.scoped_activity_type(action, scope, single_event_type)
    SCOPED_ACTIVITY_TYPES.dig(action, scope) || single_event_type
  end

  def subjects
    calendar_event_subjects.map(&:subject)
  end

  def recurring?
    frequency.present? && frequency != 'ONCE'
  end

  def full_day?
    start_date.present? && end_date.present?
  end

  def event_start
    full_day? ? start_date : start_datetime
  end

  def duration
    full_day? ? (end_date - start_date).to_i.days : end_datetime - start_datetime
  end

  def part_of_series?
    recurring? || recurring_event_id?
  end

  def copyable_attributes
    attributes.except(*UNCOPIED_ATTRIBUTES)
  end

  def recurrence_rule
    attributes.slice(*RULE_ATTRIBUTES)
  end

  def build_series_copy
    CalendarEvent.new(copyable_attributes).tap { |copy| copy.user_ids = user_ids }
  end

  def occurrence_key(value)
    return if value.blank?

    if full_day?
      date = value.respond_to?(:utc) ? value.utc.to_date : value.to_date
      Time.utc(date.year, date.month, date.day)
    else
      value.to_time.utc.change(usec: 0)
    end
  end

  def first_occurrence?(occurrence)
    occurrence_key(event_start) == occurrence_key(occurrence)
  end

  def dates_at(key)
    if full_day?
      { start_date: key.to_date, end_date: key.to_date + duration }
    else
      { start_datetime: key, end_datetime: key + duration }
    end
  end

  def exception_at(key)
    exception = exceptions.find_by(original_start_at: key)
    return exception if exception

    exception = exceptions.build(copyable_attributes.except(*RULE_ATTRIBUTES)
                                                    .merge(dates_at(key), original_start_at: key, frequency: 'ONCE'))
    exception.user_ids = user_ids
    exception.sync_subjects!(subjects)
    exception
  end

  def locate_occurrence!(occurrence_start_at, lock: true)
    series = recurring_event || self
    series.lock! if lock

    return [series, series.occurrence_key(original_start_at)] if recurring_event_id?

    value = occurrence_start_at.to_s
    key = series.occurrence_key(series.full_day? ? Date.parse(value) : Time.zone.parse(value))
    raise ArgumentError if key.nil?

    window = series.full_day? ? [key.to_date, key.to_date] : [key - 1.second, key + 1.second]
    on_schedule = series.occurrences_between(*window, include_excluded: true)
                        .any? { |occurrence| series.occurrence_key(occurrence) == key }
    raise ArgumentError unless on_schedule

    [series, key]
  rescue ArgumentError, TypeError, RangeError
    raise ArgumentError, 'Invalid occurrence'
  end

  def occurrences_before(key)
    occurrences_between(event_start, full_day? ? key.to_date - 1.day : key - 1.second, include_excluded: true)
  end

  def truncate_before!(key)
    last = occurrences_before(key).last
    raise ArgumentError, 'Invalid occurrence' if last.nil?

    last_date = occurrence_key(last).to_date
    unless custom_frequency?
      self.interval_unit = frequency
      self.interval = 1
      self.frequency = 'CUSTOM'
    end
    self.repeat_count = nil
    self.repeat_until = Time.utc(last_date.year, last_date.month, last_date.day).end_of_day
    save!
  end

  def sync_subjects!(new_subjects)
    if new_record?
      self.calendar_event_subjects = new_subjects.map { |subject| CalendarEventSubject.new(subject: subject) }
      return true
    end

    existing_subjects = calendar_event_subjects.to_a
    added_subjects = new_subjects.reject { |subject| existing_subjects.any? { |event_subject| event_subject.subject == subject } }
    removed_subjects = existing_subjects.reject { |event_subject| new_subjects.include?(event_subject.subject) }

    added_subjects.each { |subject| calendar_event_subjects.create!(subject: subject) }
    removed_subjects.each(&:destroy!)
    calendar_event_subjects.reset

    added_subjects.any? || removed_subjects.any?
  end

  def series_ended?(time)
    return false unless recurring?

    first_event_start = event_start
    return false if first_event_start.blank?

    if custom_frequency? && repeat_count
      last = first_event_start.advance(Constants::CALENDAR_EVENT_INTERVAL_UNITS_STEP.fetch(interval_unit) => [interval.to_i, 1].max * (repeat_count - 1))
      return last.to_time.utc < time.to_time.utc
    end

    repeat_until.present? && repeat_until.to_date < time.to_date
  rescue RangeError, ArgumentError
    true
  end

  def occurrences_between(window_start, window_end, include_excluded: false)
    return [] if window_start.blank? || window_end.blank?

    first_event_start = event_start
    return [] if first_event_start.blank?

    from = full_day? ? window_start.to_date : window_start.to_time.utc
    to = full_day? ? window_end.to_date : window_end.to_time.utc
    return [] if to < from
    return (first_event_start.between?(from, to) ? [first_event_start] : []) unless recurring?

    step, count = case frequency
                  when 'DAILY' then [:days, 1]
                  when 'WEEKLY' then [:weeks, 1]
                  when 'MONTHLY' then [:months, 1]
                  else [Constants::CALENDAR_EVENT_INTERVAL_UNITS_STEP.fetch(interval_unit), [interval.to_i, 1].max]
                  end
    index = if from <= first_event_start
              0
            else
              days = (from.to_date - first_event_start.to_date).to_i
              months = ((from.year - first_event_start.year) * 12) + (from.month - first_event_start.month)
              units = { days: days, weeks: days / 7, months: months, years: months / 12 }.fetch(step)

              [(units / count) - 1, 0].max
            end
    result = []

    loop do
      occurrence = first_event_start.advance(step => count * index)
      break if occurrence > to
      break if custom_frequency? && repeat_count && index >= repeat_count
      break if repeat_until.present? && occurrence.to_date > repeat_until.to_date

      result << occurrence if occurrence >= from
      index += 1
    end

    return result if include_excluded

    excluded_starts = if new_record?
                        Array(excluded_occurrence_starts)
                      elsif exceptions.loaded?
                        exceptions.map(&:original_start_at)
                      else
                        exceptions.pluck(:original_start_at)
                      end
    excluded_keys = excluded_starts.compact.to_set { |start| occurrence_key(start) }
    result.reject { |occurrence| excluded_keys.include?(occurrence_key(occurrence)) }
  rescue ArgumentError, TypeError, NoMethodError, KeyError, RangeError
    []
  end

  # [occurrence, start time, end time] of the occurrences that end after window_start and start before window_end.
  # Full-day occurrences span whole days in the current time zone, so they overlap anything on those days.
  def occurrences_overlapping(window_start, window_end)
    occurrences_between(window_start - duration, window_end).filter_map do |occurrence|
      start_at, end_at = if full_day?
                           [occurrence.in_time_zone, (occurrence + duration + 1.day).in_time_zone]
                         else
                           [occurrence, occurrence + duration]
                         end
      [occurrence, start_at, end_at] if end_at > window_start && start_at < window_end
    end
  end

  def occurrence_ranges_between(window_start, window_end)
    occurrences_overlapping(window_start, window_end).map { |_occurrence, start_at, end_at| [start_at, end_at] }
  end

  def as_occurrence(start)
    clone.tap { |copy| copy.occurrence_start = start }
  end

  private

  def subjects_present
    errors.add(:calendar_event_subjects, :blank) if calendar_event_subjects.reject(&:marked_for_destruction?).empty?
  end

  def custom_validations
    subjects = calendar_event_subjects.reject(&:marked_for_destruction?).map(&:subject)
    case subjects.first
    when RepositoryRow
      validate_repository_row_subjects(subjects)
    end
  end

  def validate_repository_row_subjects(subjects)
    return if subjects.all? { |subject| subject.is_a?(RepositoryRow) } && subjects.map(&:repository_id).uniq.size == 1

    errors.add(:base, I18n.t('equipment_bookings.errors.multiple_inventories'))
  end

  def exception_not_recurring
    errors.add(:frequency, :invalid) if recurring?
  end

  def recurrence_fields_consistent
    unless custom_frequency?
      %i(interval interval_unit repeat_count).each do |attribute|
        errors.add(attribute, :present) if self[attribute].present?
      end
    end
    errors.add(:repeat_until, :present) if repeat_until.present? && (!recurring? || (custom_frequency? && repeat_count.present?))
  end

  def custom_frequency?
    frequency == 'CUSTOM'
  end

  def repeat_until_not_before_start
    start = start_date || start_datetime
    return if start.blank?

    errors.add(:repeat_until, :invalid) if repeat_until.to_date < start.to_date
  end

  def reset_reminder_sent
    self.reminder_sent = false
    self.last_reminded_occurrence_at = nil
  end
end
