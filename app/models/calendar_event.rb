# frozen_string_literal: true

class CalendarEvent < ApplicationRecord
  belongs_to :team
  belongs_to :created_by, class_name: 'User'
  has_many :calendar_event_participants, inverse_of: :calendar_event, dependent: :destroy
  has_many :users, through: :calendar_event_participants, dependent: :destroy
  has_many :calendar_event_subjects, inverse_of: :calendar_event, dependent: :destroy

  before_save :reset_reminder_sent, if: lambda {
    start_date_changed? || start_datetime_changed? || frequency_changed? || interval_changed? ||
      interval_unit_changed? || repeat_count_changed? || repeat_until_changed?
  }

  validates :description, length: { maximum: Constants::CALENDAR_EVENT_DESCRIPTION_MAX_LENGTH }
  validates :frequency, inclusion: { in: Constants::CALENDAR_EVENT_FREQUENCIES }, allow_nil: true
  validates :interval, numericality: { only_integer: true, greater_than_or_equal_to: 1, less_than_or_equal_to: Constants::CALENDAR_EVENT_MAX_INTERVAL }, if: :custom_frequency?
  validates :interval_unit, inclusion: { in: Constants::CALENDAR_EVENT_INTERVAL_UNITS }, if: :custom_frequency?
  validates :repeat_count, numericality: { only_integer: true, greater_than_or_equal_to: 1,
                                           less_than_or_equal_to: Constants::CALENDAR_EVENT_MAX_REPEAT_COUNT },
                           allow_nil: true, if: :custom_frequency?
  validate :repeat_until_not_before_start, if: -> { custom_frequency? && repeat_until.present? }
  validate :recurrence_fields_consistent
  validate :subjects_present
  validate :custom_validations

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
  scope :event_sub_type_filter, ->(sub_types) { where(event_sub_type: sub_types) }

  def subjects
    calendar_event_subjects.map(&:subject)
  end

  def recurring?
    frequency.present? && frequency != 'ONCE'
  end

  def full_day?
    start_date.present? && end_date.present?
  end

  def series_ended?(time)
    return false unless recurring?

    first = full_day? ? start_date : start_datetime
    return false if first.blank?

    if custom_frequency? && repeat_count
      last = first.advance(Constants::CALENDAR_EVENT_INTERVAL_UNITS_STEP.fetch(interval_unit) => [interval.to_i, 1].max * (repeat_count - 1))
      return last.to_time.utc < time.to_time.utc
    end

    repeat_until.present? && repeat_until.to_date < time.to_date
  rescue RangeError, ArgumentError
    true
  end

  def occurrences_between(window_start, window_end)
    return [] if window_start.blank? || window_end.blank?

    first = full_day? ? start_date : start_datetime
    return [] if first.blank?

    from = full_day? ? window_start.to_date : window_start.to_time.utc
    to = full_day? ? window_end.to_date : window_end.to_time.utc
    return [] if to < from
    return [first].select { |occurrence| occurrence.between?(from, to) } unless recurring?

    step, count = case frequency
                  when 'DAILY' then [:days, 1]
                  when 'WEEKLY' then [:weeks, 1]
                  when 'MONTHLY' then [:months, 1]
                  else [Constants::CALENDAR_EVENT_INTERVAL_UNITS_STEP.fetch(interval_unit), [interval.to_i, 1].max]
                  end
    index = if from <= first
              0
            else
              days = (from.to_date - first.to_date).to_i
              months = ((from.year - first.year) * 12) + (from.month - first.month)
              units = { days: days, weeks: days / 7, months: months, years: months / 12 }.fetch(step)

              [(units / count) - 1, 0].max
            end
    result = []

    loop do
      occurrence = first.advance(step => count * index)
      break if occurrence > to || recurrence_ended?(occurrence, index)

      result << occurrence if occurrence >= from
      index += 1
    end

    result
  rescue ArgumentError, TypeError, NoMethodError, KeyError, RangeError
    []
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

  def recurrence_fields_consistent
    unless custom_frequency?
      %i(interval interval_unit repeat_count).each do |attribute|
        errors.add(attribute, :present) if self[attribute].present?
      end
    end
    errors.add(:repeat_until, :present) if repeat_until.present? && (!recurring? || (custom_frequency? && repeat_count.present?))
  end

  def recurrence_ended?(occurrence, index)
    return true if custom_frequency? && repeat_count && index >= repeat_count

    repeat_until.present? && occurrence.to_date > repeat_until.to_date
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
