# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Api::V1::Entities::InventoryItemsController', type: :request do
  before :all do
    @user = create(:user)
    @another_user = create(:user)
    @team1 = create(:team, created_by: @user)
    @team2 = create(:team, created_by: @user)
    @foreign_team = create(:team, created_by: @another_user)

    @inventory1 = create(:repository, created_by: @user, team: @team1)
    @inventory2 = create(:repository, created_by: @user, team: @team2)
    @locked_inventory = create(:repository, created_by: @user, team: @team2)
    @locked_inventory.update_column(:type, SoftLockedRepository.name)
    @foreign_inventory = create(:repository, created_by: @another_user, team: @foreign_team)

    text_column = create(:repository_column, repository: @inventory1, data_type: :RepositoryTextValue)

    @item1 = create(:repository_row, name: 'Alpha item', created_by: @user, repository: @inventory1)
    @item2 = create(:repository_row, name: 'Beta item', created_by: @user, repository: @inventory2)
    @archived_item = create(:repository_row, :archived, created_by: @user, repository: @inventory1)
    @locked_item = create(:repository_row, created_by: @user, repository: @locked_inventory)
    @foreign_item = create(:repository_row, created_by: @another_user, repository: @foreign_inventory)

    create(:repository_text_value, data: 'text',
                                   repository_cell_attributes: { repository_row: @item1, repository_column: text_column })

    @valid_headers = { Authorization: "Bearer #{generate_token(@user.id)}" }
  end

  def ids(response_json)
    response_json[:data].pluck('id').map(&:to_i)
  end

  describe 'GET #index' do
    it 'returns items from inventories of all teams of the user, including locked inventories' do
      get api_v1_entities_inventory_items_path, headers: @valid_headers

      expect(ids(json)).to match_array([@item1.id, @item2.id, @archived_item.id, @locked_item.id])
    end

    it 'renders items without cells, with the inventory relationship and a link to the regular API' do
      get api_v1_entities_inventory_items_path(filter: { inventory_id: @inventory1.code, archived: false }),
          headers: @valid_headers

      expect(ids(json)).to eq([@item1.id])
      item_json = json[:data].first
      expect(item_json['relationships']).not_to have_key('inventory_cells')
      expect(item_json['relationships']['inventory']['data']['id'].to_i).to eq @inventory1.id
      expect(item_json['links']['self']).to end_with(
        api_v1_team_inventory_item_path(team_id: @team1.id, inventory_id: @inventory1.id, id: @item1.id)
      )
    end

    it 'filters by query' do
      get api_v1_entities_inventory_items_path(filter: { query: 'beta' }), headers: @valid_headers
      expect(ids(json)).to eq([@item2.id])

      get api_v1_entities_inventory_items_path(filter: { query: @item1.code }), headers: @valid_headers
      expect(ids(json)).to include(@item1.id)
    end
  end

  describe 'GET #show' do
    it 'returns the item by prefixed ID' do
      get api_v1_entities_inventory_item_path(id: @item1.code), headers: @valid_headers

      expect(response).to have_http_status(:ok)
      expect(json[:data]['id'].to_i).to eq @item1.id
      expect(json[:data]['relationships']).not_to have_key('inventory_cells')
    end

    it 'returns not found for an item in another team' do
      get api_v1_entities_inventory_item_path(id: @foreign_item.id), headers: @valid_headers

      expect(response).to have_http_status(:not_found)
    end
  end
end
