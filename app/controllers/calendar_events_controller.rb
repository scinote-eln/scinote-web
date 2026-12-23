# frozen_string_literal: true

class CalendarEventsController < ApplicationController
  include ApplicationHelper

  before_action :check_calendar_events_enabled
  before_action :load_parent, only: :index
  before_action :load_subjects, only: %i(create update check_create_overlaps check_update_overlaps)
  before_action :load_calendar_event, except: %i(index create check_create_overlaps search)
  before_action :check_read_permission, only: :show
  before_action :check_manage_permission, except: %i(index show create check_create_overlaps search)
  before_action :check_series_manage_permission, only: %i(update destroy check_update_overlaps)
  before_action :check_subject_permission, only: %i(create update check_create_overlaps check_update_overlaps)

  def index
    return render json: { errors: I18n.t('general.error') }, status: :bad_request unless calendar_window

    load_calendar_events!
    filter_calendar_events!

    respond_to do |format|
      format.json do
        window_start, window_end = calendar_window

        render json: (
          @calendar_events.includes(:created_by, :users, :exceptions, calendar_event_subjects: :subject).flat_map do |event|
            event.occurrences_between(window_start - event.duration, window_end).map { |start| event.as_occurrence(start) }
          end
        ), each_serializer: CalendarEventSerializer
      end
    end
  end

  def search
    service = CalendarEvents::SearchService.new(
      user: current_user,
      team: current_team,
      query: params[:query],
      cursor: params[:cursor]
    )
    calendar_events = service.call

    render json: calendar_events,
           each_serializer: CalendarEventSerializer,
           meta: { next_cursor: service.next_cursor }
  end

  def show
    respond_to do |format|
      format.json do
        render json: @calendar_event,
               each_serializer: CalendarEventSerializer
      end
    end
  end

  def create
    ActiveRecord::Base.transaction do
      @calendar_event = CalendarEvent.new(calendar_event_params.merge(team: current_team, created_by: current_user))
      @subjects.each { |subject| @calendar_event.calendar_event_subjects.build(subject: subject) }
      @calendar_event.save!
      log_activity(@calendar_event, @calendar_event.recurring? ? :create_recurring_booking_event : :calendar_event_created,
                   { participant_user_ids: @calendar_event.user_ids.join(',') })
      @calendar_event.user_ids.each do |user_id|
        log_activity(@calendar_event, :calendar_event_participant_created, { user_target: user_id }, notify: false)
      end
      calendar_event_annotation_notification
    end

    render json: @calendar_event, serializer: CalendarEventSerializer, user: current_user
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.error e.message
    render json: { errors: e.message }, status: :unprocessable_entity
  end

  def update
    participant_ids = Array(calendar_event_params[:user_ids]).compact_blank.map(&:to_i)
    current_participant_ids = @calendar_event.user_ids
    removed_ids = current_participant_ids - participant_ids
    new_ids = participant_ids - current_participant_ids
    old_description = @calendar_event.description
    old_subject_ids = @calendar_event.calendar_event_subjects.map(&:subject_id).sort
    scope = recurring_scope

    ActiveRecord::Base.transaction do
      @calendar_event = CalendarEvents::UpdateService.call(
        event: @calendar_event,
        params: calendar_event_params,
        subjects: @subjects,
        scope: params[:scope],
        occurrence_start_at: params[:occurrence_start_at]
      )
      subjects_changed = @calendar_event.calendar_event_subjects.map(&:subject_id).sort != old_subject_ids

      calendar_event_annotation_notification(old_description) if @calendar_event.description != old_description

      updated_type = CalendarEvent.scoped_activity_type(:update, scope, :calendar_event_updated)
      added_type = CalendarEvent.scoped_activity_type(:add_user, scope, :calendar_event_participant_created)
      removed_type = CalendarEvent.scoped_activity_type(:remove_user, scope, :calendar_event_participant_deleted)

      if @calendar_event.saved_changes? || subjects_changed
        log_activity(@calendar_event, updated_type, { participant_user_ids: (@calendar_event.user_ids - new_ids).join(',') }, notify: notify_param)
      end
      new_ids.each do |user_id|
        log_activity(@calendar_event, added_type, { user_target: user_id }, notify: notify_param)
      end
      removed_ids.each { |user_id| log_activity(@calendar_event, removed_type, { user_target: user_id }, notify: false) }
    end

    render json: @calendar_event, serializer: CalendarEventSerializer, user: current_user
  rescue ActiveRecord::RecordInvalid, ArgumentError => e
    Rails.logger.error e.message
    render json: { errors: e.message }, status: :unprocessable_entity
  end

  def destroy
    scope = recurring_scope

    ActiveRecord::Base.transaction do
      series, key = @calendar_event.locate_occurrence!(params[:occurrence_start_at]) if scope
      deleted_type = CalendarEvent.scoped_activity_type(:delete, scope, :calendar_event_deleted)

      participant_ids = scope.in?(%w(following all)) ? series.user_ids | @calendar_event.user_ids : @calendar_event.user_ids
      log_activity(@calendar_event, deleted_type, { participant_user_ids: participant_ids.join(',') }, notify: notify_param)

      case scope
      when nil then @calendar_event.destroy!
      when 'this'
        (@calendar_event.recurring_event_id? ? @calendar_event : series.exception_at(key)).update!(cancelled: true)
      when 'following'
        series.exceptions.where(original_start_at: key..).destroy_all
        series.first_occurrence?(key) ? series.destroy! : series.truncate_before!(key)
      when 'all' then series.destroy!
      else raise ArgumentError, "Invalid scope: #{scope}"
      end
    end

    render json: { message: :ok }
  rescue ActiveRecord::RecordInvalid, ArgumentError => e
    render json: { errors: e.message }, status: :unprocessable_entity
  end

  def check_create_overlaps
    event = CalendarEvent.new(calendar_event_params.merge(team: current_team, created_by: current_user))
    @subjects.each { |subject| event.calendar_event_subjects.build(subject: subject) }
    unless event.valid?
      return render json: { errors: event.errors.full_messages.to_sentence }, status: :unprocessable_entity
    end

    subjects = CalendarEvents::FindOverlappingSubjectsService.call(event: event, subjects: @subjects)

    render json: { data: subjects.map { |subject| { id: subject.id, name: subject.name, code: subject.code } } }
  end

  def check_update_overlaps
    event = CalendarEvents::UpdateService.new(
      event: @calendar_event,
      params: calendar_event_params,
      subjects: @subjects,
      scope: params[:scope],
      occurrence_start_at: params[:occurrence_start_at]
    ).preview
    unless event.valid?
      return render json: { errors: event.errors.full_messages.to_sentence }, status: :unprocessable_entity
    end

    subjects = CalendarEvents::FindOverlappingSubjectsService.call(
      event: event,
      subjects: @subjects,
      exclude_series_id: @calendar_event.recurring_event_id || @calendar_event.id
    )

    render json: { data: subjects.map { |subject| { id: subject.id, name: subject.name, code: subject.code } } }
  rescue ActiveRecord::RecordInvalid, ArgumentError => e
    Rails.logger.error e.message
    render json: { errors: e.message }, status: :unprocessable_entity
  end

  private

  def check_calendar_events_enabled
    render_404 unless Repository.equipment_booking_enabled?
  end

  def load_calendar_event
    @calendar_event = CalendarEvent.find_by(id: params[:id])
    render_404 unless @calendar_event
  end

  def load_parent
    @parent = case params[:parent_type]
              when 'Repository'
                @parent = Repository.readable_by_user(current_user).find(params[:parent_id])
              else
                raise NotImplementedError
              end
  end

  def load_subjects
    subject_ids = Array(params[:subject_ids].presence || params[:subject_id]).compact_blank.map(&:to_i).uniq

    case params[:subject_type]
    when 'RepositoryRow'
      @subjects = RepositoryRow.active.where(id: subject_ids).order(:id).to_a
    else
      raise NotImplementedError
    end

    return unless @subjects.empty? || @subjects.size != subject_ids.size

    render json: { errors: I18n.t('equipment_bookings.errors.invalid_items') }, status: :unprocessable_entity
  end

  def calendar_event_params
    if params[:start_date].present? && params[:end_date].present?
      params[:start_datetime] = nil
      params[:end_datetime] = nil
    else
      params[:start_date] = nil
      params[:end_date] = nil
    end

    params.permit(
      :name,
      :start_datetime,
      :start_date,
      :end_datetime,
      :end_date,
      :event_type,
      :event_sub_type,
      :description,
      :frequency,
      :interval,
      :interval_unit,
      :repeat_count,
      :repeat_until,
      user_ids: [],
      metadata: {}
    )
  end

  def check_read_permission
    subject = @calendar_event.subjects.first
    case subject
    when RepositoryRow
      render_403 unless can_read_equipment_bookings?(subject.repository)
    else
      raise NotImplementedError
    end
  end

  def check_subject_permission
    repositories = @subjects.map(&:repository).uniq
    render_403 unless repositories.all? { |repository| can_create_equipment_bookings?(repository) }
  end

  def check_manage_permission
    can_manage_event?(@calendar_event)
  end

  # Scopes reaching past a single override change its parent series, which may sit in another inventory
  def check_series_manage_permission
    return unless params[:scope].in?(%w(following all)) && @calendar_event.recurring_event_id?

    can_manage_event?(@calendar_event.recurring_event)
  end

  def can_manage_event?(calendar_event)
    subject = calendar_event.subjects.first
    case subject
    when RepositoryRow
      render_403 unless can_manage_equipment_bookings?(subject.repository)
    else
      raise NotImplementedError
    end
  end

  def calendar_window
    return @calendar_window if defined?(@calendar_window)

    window_start = Time.zone.parse(params[:start_date].to_s)
    window_end = Time.zone.parse(params[:end_date].to_s)
    valid = window_start && window_end && window_start <= window_end &&
            window_end <= window_start + Constants::CALENDAR_EVENT_MAX_WINDOW
    @calendar_window = valid ? [window_start, window_end] : nil
  rescue ArgumentError
    @calendar_window = nil
  end

  def recurring_scope
    params[:scope] if params[:scope].present? && @calendar_event.part_of_series?
  end

  def log_activity(calendar_event, type_of, message_items = {}, notify: true)
    subject = calendar_event.subjects.first

    Activities::CreateActivityService
      .call(activity_type: type_of,
            owner: current_user,
            team: subject.team,
            subject: subject,
            message_items: {
              event: calendar_event.name,
              repository_row: subject.id,
              calendar_event_id: calendar_event.id
            }.merge(message_items),
            skip_notification: !notify)
  end

  def notify_param
    ActiveModel::Type::Boolean.new.cast(params[:notify]) || false
  end

  def calendar_event_annotation_notification(old_description = nil)
    subjects = @calendar_event.subjects
    return if subjects.empty?

    title = t('notifications.calendar_event_annotation_title',
              user: current_user.full_name,
              event: @calendar_event.name,
              repository_row: subjects.map(&:name).join(', '))

    smart_annotation_notification(
      old_text: old_description,
      new_text: @calendar_event.description,
      subject: subjects.first,
      title: title
    )
  end

  def load_calendar_events!
    @calendar_events =
      case params[:event_type]
      when 'equipment_booking'
        CalendarEvent.active.repository_rows_filter(@parent.repository_rows.select(:id))
      else
        CalendarEvent.active
                     .where(team_id: current_user.teams.select(:id))
                     .where(event_type: params[:event_type])
      end
  end

  def filter_calendar_events!
    if @parent.is_a?(Repository) # Repository related filters
      @calendar_events = @calendar_events.repository_filter(@parent.id)
      @calendar_events = @calendar_events.repository_rows_filter(params[:filters][:subject_ids]) if params.dig(:filters, :subject_ids).present?
    end

    # General filters
    if params.dig(:filters, :sub_types).present?
      selected_sub_types = params[:filters][:sub_types].select { |_, v| v == 'true' }.keys
      @calendar_events = @calendar_events.event_sub_type_filter(selected_sub_types)
    end
    @calendar_events = @calendar_events.datetime_filter(*calendar_window)
    @calendar_events = @calendar_events.assigned_users_filter(params[:filters][:assigned_user_ids]) if params.dig(:filters, :assigned_user_ids).present?
  end
end
