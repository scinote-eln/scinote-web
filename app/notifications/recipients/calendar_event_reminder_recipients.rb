# frozen_string_literal: true

class Recipients::CalendarEventReminderRecipients
  def initialize(params)
    @params = params
  end

  def recipients
    calendar_event = CalendarEvent.find(@params[:calendar_event_id])
    users = User.where(id: calendar_event.user_ids + [calendar_event.created_by_id])

    # all items of an event sit in one inventory; people who lost access to it are not reminded
    repository = calendar_event.subjects.first&.repository
    return users unless repository

    users.where(id: repository.users_with_permission(RepositoryPermissions::READ).select(:id))
  end
end
