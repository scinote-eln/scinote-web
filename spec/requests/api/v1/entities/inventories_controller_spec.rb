# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Api::V1::Entities::InventoriesController', type: :request do
  before :all do
    @user = create(:user)
    @another_user = create(:user)
    @team1 = create(:team, created_by: @user)
    @team2 = create(:team, created_by: @user)
    @foreign_team = create(:team, created_by: @another_user)

    @inventory1 = create(:repository, name: 'Alpha inventory', created_by: @user, team: @team1)
    @inventory2 = create(:repository, name: 'Beta inventory', created_by: @user, team: @team2)
    @archived_inventory = create(:repository, :archived, created_by: @user, team: @team1)
    @locked_inventory = create(:repository, created_by: @user, team: @team1)
    @locked_inventory.update_column(:type, SoftLockedRepository.name)
    @shared_inventory = create(:repository, :read_shared, created_by: @another_user, team: @foreign_team)
    @foreign_inventory = create(:repository, created_by: @another_user, team: @foreign_team)

    @valid_headers = { Authorization: "Bearer #{generate_token(@user.id)}" }
  end

  def ids(response_json)
    response_json[:data].pluck('id').map(&:to_i)
  end

  describe 'GET #index' do
    it 'returns inventories of all teams of the user, including locked, but not shared inventories' do
      get api_v1_entities_inventories_path, headers: @valid_headers

      expect(ids(json)).to match_array([@inventory1.id, @inventory2.id, @archived_inventory.id, @locked_inventory.id])
    end

    it 'adds a link to the regular API' do
      get api_v1_entities_inventories_path(filter: { name: 'beta' }), headers: @valid_headers

      expect(ids(json)).to eq([@inventory2.id])
      expect(json[:data].first['links']['self'])
        .to end_with(api_v1_team_inventory_path(team_id: @team2.id, id: @inventory2.id))
    end

    it 'filters by archived' do
      get api_v1_entities_inventories_path(filter: { archived: false }), headers: @valid_headers

      expect(ids(json)).to match_array([@inventory1.id, @inventory2.id, @locked_inventory.id])
    end
  end

  describe 'GET #show' do
    it 'returns the inventory by prefixed ID' do
      get api_v1_entities_inventory_path(id: @inventory1.code), headers: @valid_headers

      expect(response).to have_http_status(:ok)
      expect(json[:data]['id'].to_i).to eq @inventory1.id
    end

    it 'returns locked inventories' do
      get api_v1_entities_inventory_path(id: @locked_inventory.id), headers: @valid_headers

      expect(response).to have_http_status(:ok)
      expect(json[:data]['id'].to_i).to eq @locked_inventory.id
    end

    it 'returns not found for shared and foreign inventories' do
      [@shared_inventory, @foreign_inventory].each do |inventory|
        get api_v1_entities_inventory_path(id: inventory.id), headers: @valid_headers

        expect(response).to have_http_status(:not_found)
      end
    end
  end
end
