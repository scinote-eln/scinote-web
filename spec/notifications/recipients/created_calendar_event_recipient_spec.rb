# frozen_string_literal: true

require 'rails_helper'

describe Recipients::CreatedCalendarEventRecipient do
  let(:owner) { create :user }
  let(:team) { create :team, created_by: owner }
  let(:viewer_role) { UserRole.find_by(name: I18n.t('user_roles.predefined.viewer')) || create(:viewer_role) }
  let(:repository) { create :repository, team: team, created_by: owner }
  let(:row) { create :repository_row, repository: repository, created_by: owner, last_modified_by: owner }
  let(:reader) { create :user }
  let(:outsider) { create :user }

  before { create_user_assignment(repository, viewer_role, reader) }

  def activity_for(target)
    Activities::CreateActivityService.call(
      activity_type: :calendar_event_participant_created, owner: owner, team: team, subject: row,
      message_items: { event: 'Spin', repository_row: row.id, calendar_event_id: -1, user_target: target.id },
      skip_notification: true
    ).activity
  end

  it 'returns the added user when they can read the inventory' do
    expect(described_class.new(activity_id: activity_for(reader).id).recipients).to contain_exactly(reader)
  end

  it 'returns nobody when the added user cannot read the inventory' do
    expect(described_class.new(activity_id: activity_for(outsider).id).recipients).to be_empty
  end

  it 'never returns the actor' do
    expect(described_class.new(activity_id: activity_for(owner).id).recipients).to be_empty
  end
end
