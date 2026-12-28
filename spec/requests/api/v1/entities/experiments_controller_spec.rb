# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Api::V1::Entities::ExperimentsController', type: :request do
  before :all do
    @user = create(:user)
    @another_user = create(:user)
    @team1 = create(:team, created_by: @user)
    @team2 = create(:team, created_by: @user)
    @foreign_team = create(:team, created_by: @another_user)

    @project1 = create(:project, created_by: @user, team: @team1)
    @project2 = create(:project, created_by: @user, team: @team2)
    @archived_project = create(:project, created_by: @user, team: @team1, archived: true)
    @foreign_project = create(:project, created_by: @another_user, team: @foreign_team)

    @experiment1 = create(:experiment, name: 'Alpha experiment', created_by: @user, project: @project1)
    @experiment2 = create(:experiment, name: 'Beta experiment', created_by: @user, project: @project2,
                                       started_at: Time.zone.now)
    @archived_experiment = create(:experiment, created_by: @user, project: @project1, archived: true)
    @experiment_in_archived_project = create(:experiment, created_by: @user, project: @archived_project)
    @foreign_experiment = create(:experiment, created_by: @another_user, project: @foreign_project)

    @valid_headers = { Authorization: "Bearer #{generate_token(@user.id)}" }
  end

  def ids(response_json)
    response_json[:data].pluck('id').map(&:to_i)
  end

  describe 'GET #index' do
    it 'returns experiments from all teams of the user' do
      get api_v1_entities_experiments_path, headers: @valid_headers

      expect(ids(json)).to match_array(
        [@experiment1.id, @experiment2.id, @archived_experiment.id, @experiment_in_archived_project.id]
      )
    end

    it 'adds a link to the regular API' do
      get api_v1_entities_experiments_path(filter: { project_id: @project2.code }), headers: @valid_headers

      expect(ids(json)).to eq([@experiment2.id])
      expect(json[:data].first['links']['self']).to end_with(
        api_v1_team_project_experiment_path(team_id: @team2.id, project_id: @project2.id, id: @experiment2.id)
      )
    end

    it 'considers experiments in archived projects as archived' do
      get api_v1_entities_experiments_path(filter: { archived: true }), headers: @valid_headers
      expect(ids(json)).to match_array([@archived_experiment.id, @experiment_in_archived_project.id])

      get api_v1_entities_experiments_path(filter: { archived: false }), headers: @valid_headers
      expect(ids(json)).to match_array([@experiment1.id, @experiment2.id])
    end

    it 'filters by status' do
      get api_v1_entities_experiments_path(filter: { status: 'in_progress' }), headers: @valid_headers

      expect(ids(json)).to eq([@experiment2.id])
    end

    it 'filters by name' do
      get api_v1_entities_experiments_path(filter: { name: 'alpha' }), headers: @valid_headers

      expect(ids(json)).to eq([@experiment1.id])
    end
  end

  describe 'GET #show' do
    it 'returns the experiment by prefixed ID' do
      get api_v1_entities_experiment_path(id: @experiment1.code), headers: @valid_headers

      expect(response).to have_http_status(:ok)
      expect(json[:data]['id'].to_i).to eq @experiment1.id
    end

    it 'returns not found for an experiment in another team' do
      get api_v1_entities_experiment_path(id: @foreign_experiment.id), headers: @valid_headers

      expect(response).to have_http_status(:not_found)
    end
  end
end
