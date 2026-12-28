# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Api::V1::Entities::TasksController', type: :request do
  before :all do
    MyModuleStatusFlow.ensure_default

    @user = create(:user)
    @another_user = create(:user)
    @team1 = create(:team, created_by: @user)
    @team2 = create(:team, created_by: @user)
    @foreign_team = create(:team, created_by: @another_user)

    @project1 = create(:project, created_by: @user, team: @team1)
    @project2 = create(:project, created_by: @user, team: @team2)
    @foreign_project = create(:project, created_by: @another_user, team: @foreign_team)

    @experiment1 = create(:experiment, created_by: @user, project: @project1)
    @experiment2 = create(:experiment, created_by: @user, project: @project2)
    @archived_experiment = create(:experiment, created_by: @user, project: @project2, archived: true)
    @foreign_experiment = create(:experiment, created_by: @another_user, project: @foreign_project)

    @task1 = create(:my_module, name: 'Alpha task', created_by: @user, experiment: @experiment1)
    @task2 = create(:my_module, name: 'Beta task', created_by: @user, experiment: @experiment2)
    @archived_task = create(:my_module, created_by: @user, experiment: @experiment1, archived: true)
    @task_in_archived_experiment = create(:my_module, created_by: @user, experiment: @archived_experiment)
    @foreign_task = create(:my_module, created_by: @another_user, experiment: @foreign_experiment)

    create(:user_my_module, user: @user, my_module: @task2)
    create(:user_my_module, user: @another_user, my_module: @task1)

    @valid_headers = { Authorization: "Bearer #{generate_token(@user.id)}" }
  end

  def ids(response_json)
    response_json[:data].pluck('id').map(&:to_i)
  end

  describe 'GET #index' do
    it 'returns tasks from all teams of the user' do
      get api_v1_entities_tasks_path, headers: @valid_headers

      expect(ids(json)).to match_array(
        [@task1.id, @task2.id, @archived_task.id, @task_in_archived_experiment.id]
      )
    end

    it 'adds a link to the regular API' do
      get api_v1_entities_tasks_path(filter: { experiment_id: @experiment1.id, archived: false }),
          headers: @valid_headers

      expect(ids(json)).to eq([@task1.id])
      expect(json[:data].first['links']['self']).to end_with(
        api_v1_team_project_experiment_task_path(
          team_id: @team1.id, project_id: @project1.id, experiment_id: @experiment1.id, id: @task1.id
        )
      )
    end

    it 'filters by designated users, using the me alias' do
      get api_v1_entities_tasks_path(filter: { designated_users: 'me' }), headers: @valid_headers

      expect(ids(json)).to eq([@task2.id])
    end

    it 'filters by designated users, using IDs' do
      get api_v1_entities_tasks_path(filter: { designated_users: "#{@user.id},#{@another_user.id}" }),
          headers: @valid_headers

      expect(ids(json)).to match_array([@task1.id, @task2.id])
    end

    it 'considers tasks in archived experiments as archived' do
      get api_v1_entities_tasks_path(filter: { archived: true }), headers: @valid_headers
      expect(ids(json)).to match_array([@archived_task.id, @task_in_archived_experiment.id])

      get api_v1_entities_tasks_path(filter: { archived: false }), headers: @valid_headers
      expect(ids(json)).to match_array([@task1.id, @task2.id])
    end

    it 'filters by status ID and status name' do
      status = @task1.my_module_status

      get api_v1_entities_tasks_path(filter: { status_id: status.id, archived: false }), headers: @valid_headers
      expect(ids(json)).to match_array([@task1.id, @task2.id])

      get api_v1_entities_tasks_path(filter: { status_name: status.name.upcase, archived: false }),
          headers: @valid_headers
      expect(ids(json)).to match_array([@task1.id, @task2.id])

      get api_v1_entities_tasks_path(filter: { status_name: 'nonexistent status' }), headers: @valid_headers
      expect(json[:data]).to be_empty
    end

    it 'filters by project' do
      get api_v1_entities_tasks_path(filter: { project_id: @project2.id, archived: false }), headers: @valid_headers

      expect(ids(json)).to eq([@task2.id])
    end

    it 'filters by query' do
      get api_v1_entities_tasks_path(filter: { query: 'alpha' }), headers: @valid_headers
      expect(ids(json)).to eq([@task1.id])

      get api_v1_entities_tasks_path(filter: { query: @task2.code }), headers: @valid_headers
      expect(ids(json)).to include(@task2.id)
    end
  end

  describe 'GET #show' do
    it 'returns the task by prefixed ID' do
      get api_v1_entities_task_path(id: @task1.code), headers: @valid_headers

      expect(response).to have_http_status(:ok)
      expect(json[:data]['id'].to_i).to eq @task1.id
    end

    it 'returns not found for a task in another team' do
      get api_v1_entities_task_path(id: @foreign_task.id), headers: @valid_headers

      expect(response).to have_http_status(:not_found)
    end

    it 'returns not found for an invalid ID' do
      get api_v1_entities_task_path(id: 'XX1'), headers: @valid_headers

      expect(response).to have_http_status(:not_found)
    end
  end
end
