# frozen_string_literal: true

class RepositoryDuplicatesChannel < ApplicationCable::Channel
  include Canaid::Helpers::PermissionsHelper

  def subscribed
    repository = Repository.find_by(id: params[:repository_id])
    return reject unless RepositoryBase.inventory_integrity_enabled? && repository && show_banner?(repository)

    stream_for repository
  end

  def unsubscribed
    stop_all_streams
  end

  private

  def show_banner?(repository)
    user = User.find_by(id: current_user.id)
    return false unless user

    user.permission_team = repository.team
    can_manage_repository_rows?(user, repository)
  end
end
