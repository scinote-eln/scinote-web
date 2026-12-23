# frozen_string_literal: true

require 'rails_helper'

describe Recipients::CalendarEventParticipantRecipients do
  let(:owner) { create :user }
  let(:team) { create :team, created_by: owner }
  let(:viewer_role) { UserRole.find_by(name: I18n.t('user_roles.predefined.viewer')) || create(:viewer_role) }
  let(:repository) { create :repository, team: team, created_by: owner }
  let(:row) { create :repository_row, repository: repository, created_by: owner, last_modified_by: owner }
  let(:reader) { create :user }
  let(:outsider) { create :user }

  before { create_user_assignment(repository, viewer_role, reader) }

  def activity_with(participant_ids)
    Activities::CreateActivityService.call(
      activity_type: :calendar_event_deleted, owner: owner, team: team, subject: row,
      message_items: { event: 'Spin', repository_row: row.id, calendar_event_id: -1,
                       participant_user_ids: participant_ids.join(',') },
      skip_notification: true
    ).activity
  end

  it 'returns the snapshotted people who can read the inventory, never the actor' do
    activity = activity_with([owner.id, reader.id, outsider.id])

    expect(described_class.new(activity_id: activity.id).recipients).to contain_exactly(reader)
  end

  it 'returns nobody for a missing activity' do
    expect(described_class.new(activity_id: -1).recipients).to be_empty
  end
end
