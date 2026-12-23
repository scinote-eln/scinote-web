# frozen_string_literal: true

# People on a calendar event at the time of the action, snapshotted into the activity,
# so it works after the event was deleted. The user performing the action is never notified.
class Recipients::CalendarEventParticipantRecipients
  def initialize(params)
    @params = params
  end

  def recipients
    activity = Activity.find_by(id: @params[:activity_id])
    return User.none unless activity

    user_ids = activity.message_items['participant_user_ids'].to_s.split(',').map(&:to_i) - [activity.owner_id]
    users = User.where(id: user_ids)

    case activity.subject
    when RepositoryRow
      users.where(id: activity.subject.repository.users_with_permission(RepositoryPermissions::READ).select(:id))
    else
      users
    end
  end
end
