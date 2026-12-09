# frozen_string_literal: true

class CalendarEventsController < ApplicationController
  include ApplicationHelper

  before_action :check_calendar_events_enabled
  before_action :load_parent, only: :index
  before_action :load_subjects, only: %i(create update)
  before_action :load_calendar_event, except: %i(index create)
  before_action :check_read_permission, only: :show
  before_action :check_manage_permission, except: %i(index show create)
  before_action :check_subject_permission, only: %i(create update)

  def index
    load_calendar_events!
    filter_calendar_events!

    respond_to do |format|
      format.json do
        render json: @calendar_events.includes(:created_by, :users, calendar_event_subjects: :subject),
               each_serializer: CalendarEventSerializer
      end
    end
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
      log_activity(@calendar_event, :calendar_event_created)
      calendar_event_params[:user_ids]&.each do |user_id|
        log_activity(@calendar_event, :calendar_event_participant_created, { user_target: user_id })
      end
      calendar_event_annotation_notification
    end

    render json: @calendar_event, serializer: CalendarEventSerializer, user: current_user
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.error e.message
    render json: { errors: e.message }, status: :unprocessable_entity
  end

  def update
    participant_ids = Array(calendar_event_params[:user_ids])
    current_participant_ids = @calendar_event.user_ids
    removed_ids = current_participant_ids - participant_ids
    new_ids = participant_ids - current_participant_ids
    old_description = @calendar_event.description

    ActiveRecord::Base.transaction do
      @calendar_event.update!(calendar_event_params)
      event_changed = @calendar_event.saved_changes?
      description_changed = @calendar_event.saved_change_to_description?
      subjects_changed = update_subjects!
      @calendar_event.validate!

      calendar_event_annotation_notification(old_description) if description_changed

      log_activity(@calendar_event, :calendar_event_updated) if event_changed || subjects_changed
      new_ids.each { |user_id| log_activity(@calendar_event, :calendar_event_participant_created, { user_target: user_id }) }
      removed_ids.each { |user_id| log_activity(@calendar_event, :calendar_event_participant_deleted, { user_target: user_id }) }
    end

    render json: @calendar_event, serializer: CalendarEventSerializer, user: current_user
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.error e.message
    render json: { errors: e.message }, status: :unprocessable_entity
  end

  def destroy
    ActiveRecord::Base.transaction do
      log_activity(@calendar_event, :calendar_event_deleted, { participant_user_ids: @calendar_event.user_ids.join(',') })

      @calendar_event.destroy!
      render json: { message: :ok }
    rescue ActiveRecord::RecordInvalid => e
      render json: { error: e.message }, status: :unprocessable_entity
      raise ActiveRecord::Rollback
    end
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
    subject = @calendar_event.subjects.first
    case subject
    when RepositoryRow
      render_403 unless can_manage_equipment_bookings?(subject.repository)
    else
      raise NotImplementedError
    end
  end

  def update_subjects!
    existing_subjects = @calendar_event.calendar_event_subjects.to_a
    added_subjects = @subjects.reject { |subject| existing_subjects.any? { |event_subject| event_subject.subject == subject } }
    removed_subjects = existing_subjects.reject { |event_subject| @subjects.include?(event_subject.subject) }

    added_subjects.each { |subject| @calendar_event.calendar_event_subjects.create!(subject: subject) }
    removed_subjects.each(&:destroy!)
    @calendar_event.calendar_event_subjects.reset

    added_subjects.any? || removed_subjects.any?
  end

  def log_activity(calendar_event, type_of, message_items = {})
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
            }.merge(message_items))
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
        CalendarEvent.repository_rows_filter(@parent.repository_rows.select(:id))
      else
        CalendarEvent.where(team_id: current_user.teams.select(:id))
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
    @calendar_events = @calendar_events.datetime_filter(params[:start_date], params[:end_date]) if params[:start_date].present? && params[:end_date].present?
    @calendar_events = @calendar_events.assigned_users_filter(params[:filters][:assigned_user_ids]) if params.dig(:filters, :assigned_user_ids).present?
  end
end
