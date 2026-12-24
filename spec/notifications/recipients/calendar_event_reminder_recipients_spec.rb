# frozen_string_literal: true

require 'rails_helper'

describe Recipients::CalendarEventReminderRecipients do
  let(:owner) { create :user }
  let(:team) { create :team, created_by: owner }
  let(:viewer_role) { UserRole.find_by(name: I18n.t('user_roles.predefined.viewer')) || create(:viewer_role) }
  let(:repository) { create :repository, team: team, created_by: owner }
  let(:row) { create :repository_row, repository: repository, created_by: owner, last_modified_by: owner }
  let(:reader) { create :user }
  let(:outsider) { create :user }
  let(:event) do
    create :calendar_event, created_by: owner, team: team, subject: row, user_ids: [reader.id, outsider.id]
  end

  before { create_user_assignment(repository, viewer_role, reader) }

  it 'returns the creator and the people who can read the inventory' do
    expect(described_class.new(calendar_event_id: event.id).recipients).to contain_exactly(owner, reader)
  end

  it 'leaves out a creator who lost access to the inventory' do
    repository.user_assignments.find_by(user: owner).destroy!

    expect(described_class.new(calendar_event_id: event.id).recipients).to contain_exactly(reader)
  end
end
