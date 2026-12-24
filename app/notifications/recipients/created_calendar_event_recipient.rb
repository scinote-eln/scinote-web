# frozen_string_literal: true

class Recipients::CreatedCalendarEventRecipient
  def initialize(params)
    @params = params
  end

  def recipients
    activity = Activity.find(@params[:activity_id])
    target_user_id = activity.message_items.dig('user_target', 'id')

    return User.none if target_user_id == activity.owner_id

    users = User.where(id: target_user_id)

    case activity.subject
    when RepositoryRow
      users.where(id: activity.subject.repository.users_with_permission(RepositoryPermissions::READ).select(:id))
    else
      users
    end
  end
end
