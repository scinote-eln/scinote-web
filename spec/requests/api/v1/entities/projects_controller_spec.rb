# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Api::V1::Entities::ProjectsController', type: :request do
  before :all do
    @user = create(:user)
    @another_user = create(:user)
    @team1 = create(:team, created_by: @user)
    @team2 = create(:team, created_by: @user)
    @foreign_team = create(:team, created_by: @another_user)

    @project1 = create(:project, name: 'Alpha project', created_by: @user, team: @team1)
    @project2 = create(:project, name: 'Beta project', created_by: @user, team: @team2)
    @archived_project = create(:project, name: 'Archived project', created_by: @user, team: @team1, archived: true)
    @started_project = create(:project, name: 'Started project', created_by: @user, team: @team2,
                                        started_at: Time.zone.now)
    @foreign_project = create(:project, created_by: @another_user, team: @foreign_team)

    @valid_headers = { Authorization: "Bearer #{generate_token(@user.id)}" }
  end

  def ids(response_json)
    response_json[:data].pluck('id').map(&:to_i)
  end

  describe 'GET #index' do
    it 'returns projects from all teams of the user, but not from other teams' do
      get api_v1_entities_projects_path, headers: @valid_headers

      expect(response).to have_http_status(:ok)
      expect(ids(json)).to match_array(
        [@project1.id, @project2.id, @archived_project.id, @started_project.id]
      )
    end

    it 'serializes with the regular serializer and adds a link to the regular API' do
      get api_v1_entities_projects_path(filter: { team_id: @team1.id, archived: false }), headers: @valid_headers

      project_json = json[:data].first
      expect(project_json['attributes']['name']).to eq @project1.name
      expect(project_json['links']['self'])
        .to end_with(api_v1_team_project_path(team_id: @team1.id, id: @project1.id))
    end

    it 'does not return hidden projects the team owner is not assigned to' do
      hidden_project = create(:project, created_by: @another_user, team: @team1, visibility: :hidden)

      get api_v1_entities_projects_path(filter: { team_id: @team1.id }), headers: @valid_headers

      expect(ids(json)).not_to include(hidden_project.id)
      expect(ids(json)).to include(@project1.id)
    end

    it 'filters by team' do
      get api_v1_entities_projects_path(filter: { team_id: @team2.id }), headers: @valid_headers

      expect(ids(json)).to match_array([@project2.id, @started_project.id])
    end

    it 'does not return projects from teams the user is not a member of when filtering by team' do
      get api_v1_entities_projects_path(filter: { team_id: @foreign_team.id }), headers: @valid_headers

      expect(json[:data]).to be_empty
    end

    it 'filters by archived' do
      get api_v1_entities_projects_path(filter: { archived: true }), headers: @valid_headers

      expect(ids(json)).to match_array([@archived_project.id])
    end

    it 'filters by status' do
      get api_v1_entities_projects_path(filter: { status: 'in_progress' }), headers: @valid_headers

      expect(ids(json)).to match_array([@started_project.id])
    end

    it 'returns bad request for an invalid status' do
      get api_v1_entities_projects_path(filter: { status: 'invalid' }), headers: @valid_headers

      expect(response).to have_http_status(:bad_request)
    end

    it 'filters by name' do
      get api_v1_entities_projects_path(filter: { name: 'alpha' }), headers: @valid_headers

      expect(ids(json)).to match_array([@project1.id])
    end

    it 'filters by query matching the prefixed ID' do
      get api_v1_entities_projects_path(filter: { query: @project2.code }), headers: @valid_headers

      expect(ids(json)).to include(@project2.id)
    end

    it 'filters by ISO 8601 timestamps' do
      @project1.update_columns(updated_at: Time.utc(2020, 1, 1, 10))

      get api_v1_entities_projects_path(filter: { updated_at: { from: '2020-01-01T09:00:00Z', to: '2020-01-01' } }),
          headers: @valid_headers
      expect(ids(json)).to match_array([@project1.id])

      get api_v1_entities_projects_path(filter: { updated_at: { from: '2020-01-01T11:00:00Z', to: '2020-01-01' } }),
          headers: @valid_headers
      expect(json[:data]).to be_empty
    end

    it 'returns bad request for an invalid timestamp' do
      get api_v1_entities_projects_path(filter: { created_at: { from: 'yesterday' } }), headers: @valid_headers

      expect(response).to have_http_status(:bad_request)
    end

    it 'sorts by timestamps' do
      @project1.update_columns(created_at: 2.days.ago)
      @project2.update_columns(created_at: 1.day.ago)

      get api_v1_entities_projects_path(filter: { archived: false, status: 'not_started' }, sort: 'created_at'),
          headers: @valid_headers
      expect(ids(json)).to eq([@project1.id, @project2.id])

      get api_v1_entities_projects_path(filter: { archived: false, status: 'not_started' }, sort: '-created_at'),
          headers: @valid_headers
      expect(ids(json)).to eq([@project2.id, @project1.id])
    end

    it 'returns bad request for an unsupported sort field' do
      get api_v1_entities_projects_path(sort: 'name'), headers: @valid_headers

      expect(response).to have_http_status(:bad_request)
    end
  end

  describe 'GET #show' do
    it 'returns the project by ID' do
      get api_v1_entities_project_path(id: @project1.id), headers: @valid_headers

      expect(response).to have_http_status(:ok)
      expect(json[:data]['id'].to_i).to eq @project1.id
      expect(json[:data]['links']['self'])
        .to end_with(api_v1_team_project_path(team_id: @team1.id, id: @project1.id))
    end

    it 'returns the project by prefixed ID' do
      get api_v1_entities_project_path(id: @project2.code), headers: @valid_headers

      expect(response).to have_http_status(:ok)
      expect(json[:data]['id'].to_i).to eq @project2.id
    end

    it 'returns not found for a project in another team' do
      get api_v1_entities_project_path(id: @foreign_project.id), headers: @valid_headers

      expect(response).to have_http_status(:not_found)
    end
  end
end
