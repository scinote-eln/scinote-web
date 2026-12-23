# frozen_string_literal: true

require 'rails_helper'

RSpec.describe RepositoryDuplicatesChannel, type: :channel do
  let(:owner_user) { create :user }
  let(:team) { create :team, created_by: owner_user }
  let(:repository) { create :repository, team: team, created_by: owner_user }
  let(:warden) { instance_double('Warden::Proxy') }

  before do
    allow(warden).to receive(:user).and_return(current_user)
    stub_connection current_user: current_user, env: { 'warden' => warden }
  end

  context 'when the user can manage the inventory items' do
    let(:current_user) { owner_user }

    it 'streams for the inventory' do
      subscribe(repository_id: repository.id)

      expect(subscription).to be_confirmed
      expect(subscription).to have_stream_for(repository)
    end
  end

  context 'when the user has no access to the inventory' do
    let(:current_user) { create :user }

    it 'rejects the subscription' do
      subscribe(repository_id: repository.id)

      expect(subscription).to be_rejected
    end
  end

  context 'when the inventory does not exist' do
    let(:current_user) { owner_user }

    it 'rejects the subscription' do
      subscribe(repository_id: -1)

      expect(subscription).to be_rejected
    end
  end
end
