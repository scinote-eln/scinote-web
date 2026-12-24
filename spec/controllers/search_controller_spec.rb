# frozen_string_literal: true

require 'rails_helper'

describe SearchController, type: :controller do
  login_user
  include_context 'reference_project_structure', {
      # result_text: true
    }

  describe 'GET index' do
    let(:action) { get :index, params: params, format: :json }

    context 'search projects' do
      let(:params) {{ q: project.name, group: 'projects' }}
      it 'correct JSON format' do

        action
        expect(response).to have_http_status(:success)
        expect(response.media_type).to eq 'application/json'
        parsed_response = JSON.parse(response.body)
        expect(parsed_response['data'].count).to eq(1)
      end
    end

    context 'search project_folders' do
      let(:project_folder) { create :project_folder, team: team }
      let(:params) {{ q: project_folder.name, group: 'project_folders' }}
      it 'correct JSON format' do

        action
        expect(response).to have_http_status(:success)
        expect(response.media_type).to eq 'application/json'
        parsed_response = JSON.parse(response.body)
        expect(parsed_response['data'].count).to eq(1)
      end
    end

    context 'search reports' do
      let(:report) do
        create :report, user: user, project: project, team: team,
                        name: 'test repot A2', description: 'test description A1'
      end
      let(:params) {{ q: report.name, group: 'reports' }}
      it 'correct JSON format' do

        action
        expect(response).to have_http_status(:success)
        expect(response.media_type).to eq 'application/json'
        parsed_response = JSON.parse(response.body)
        expect(parsed_response['data'].count).to eq(1)
      end
    end

    context 'search module_protocols' do
      let(:protocol) { my_module.protocol }
      let(:params) {{ q: 'test protocol', group: 'module_protocols' }}
      it 'correct JSON format' do
        action
        expect(response).to have_http_status(:success)
        expect(response.media_type).to eq 'application/json'
        parsed_response = JSON.parse(response.body)
        expect(parsed_response['data'].count).to eq(0)
      end
    end

    context 'search experiments' do
      let(:params) {{ q: experiment.name, group: 'experiments' }}
      it 'correct JSON format' do

        action
        expect(response).to have_http_status(:success)
        expect(response.media_type).to eq 'application/json'
        parsed_response = JSON.parse(response.body)
        expect(parsed_response['data'].count).to eq(1)
      end
    end

    context 'search tasks' do
      let(:params) {{ q: my_module.name, group: 'tasks' }}
      it 'correct JSON format' do

        action
        expect(response).to have_http_status(:success)
        expect(response.media_type).to eq 'application/json'
        parsed_response = JSON.parse(response.body)
        expect(parsed_response['data'].count).to eq(1)
      end
    end

    context 'search results' do
      let(:result) { create :result, my_module: my_module, user: user }
      let(:params) {{ q: result.name, group: 'results' }}
      it 'correct JSON format' do

        action
        expect(response).to have_http_status(:success)
        expect(response.media_type).to eq 'application/json'
        parsed_response = JSON.parse(response.body)
        expect(parsed_response['data'].count).to eq(1)
      end
    end

    context 'search protocols' do
      let(:protocol) { create :protocol, :in_repository_draft, team: team, added_by: user }
      let(:params) {{ q: protocol.name, group: 'protocols' }}
      it 'correct JSON format' do
        action
        expect(response).to have_http_status(:success)
        expect(response.media_type).to eq 'application/json'
        parsed_response = JSON.parse(response.body)
        expect(parsed_response['data'].count).to eq(1)
      end
    end

    context 'search label_templates' do
      let(:params) {{ q: 'random name', group: 'label_templates' }}
      it 'correct JSON format' do
        action
        expect(response).to have_http_status(:success)
        expect(response.media_type).to eq 'application/json'
        parsed_response = JSON.parse(response.body)
        expect(parsed_response['data'].count).to eq(0)
      end
    end

    context 'search repository_rows' do
      let(:repository) { create :repository, created_by: user, team: team }
      let(:repository_row) { create :repository_row, created_by: user, repository: repository }
      let(:params) {{ q: repository_row.name, group: 'repository_rows' }}

      it 'correct JSON format' do

        action
        expect(response).to have_http_status(:success)
        expect(response.media_type).to eq 'application/json'
        parsed_response = JSON.parse(response.body)
        expect(parsed_response['data'].count).to eq(1)
      end
    end

    context 'search assets' do
      let(:params) {{ q: 'random name', group: 'assets' }}
      it 'correct JSON format' do

        action
        expect(response).to have_http_status(:success)
        expect(response.media_type).to eq 'application/json'
        parsed_response = JSON.parse(response.body)
        expect(parsed_response['data'].count).to eq(0)
      end
    end

    context 'filter by user projects' do
      let(:params) { { q: project.name, group: 'projects', filters: { users: { 0 => user.id } } } }
      it 'correct JSON format' do
        action
        expect(response).to have_http_status(:success)
        expect(response.media_type).to eq 'application/json'
        parsed_response = JSON.parse(response.body)
        expect(parsed_response['data'].count).to eq(0)
      end
    end

    context 'filter by user tasks' do
      let(:params) { { q: project.name, group: 'tasks', filters: { users: [user.id] } } }
      it 'correct JSON format' do
        action
        expect(response).to have_http_status(:success)
        expect(response.media_type).to eq 'application/json'
        parsed_response = JSON.parse(response.body)
        expect(parsed_response['data'].count).to eq(0)
      end
    end

    context 'filter by created_at on projects' do
      let(:params) { { q: project.name, group: 'projects', filters: { created_at: { 'on' => Time.current.utc.beginning_of_day } } } }
      it 'correct JSON format' do
        action
        expect(response).to have_http_status(:success)
        expect(response.media_type).to eq 'application/json'
        parsed_response = JSON.parse(response.body)
        expect(parsed_response['data'].count).to eq(1)
      end
    end
  end

  describe 'GET quick' do
    let(:action) { get :quick, params: params, format: :json }

    context 'without filter params' do
      let(:params) { { query: project.name } }
      it 'correct JSON format' do

        action
        expect(response).to have_http_status(:success)
        expect(response.media_type).to eq 'application/json'
        parsed_response = JSON.parse(response.body)
        expect(parsed_response['data'].count).to eq(1)
      end
    end

    context 'with filter param' do
      let(:params) { {  query: project.name, filter: 'project' } }
      it 'correct JSON format with params' do
        action
        expect(response).to have_http_status(:success)
        expect(response.media_type).to eq 'application/json'
        parsed_response = JSON.parse(response.body)
        expect(parsed_response['data'].count).to eq(1)
      end
    end
  end

  describe 'calendar events' do
    let(:enabled) { true }
    let(:repository) { create :repository, created_by: user, team: team, name: 'Lab equipment' }
    let(:microscope) { create :repository_row, created_by: user, repository: repository, name: 'Zeiss microscope' }
    let(:centrifuge) { create :repository_row, created_by: user, repository: repository, name: 'Eppendorf centrifuge' }
    let!(:event) do
      create :calendar_event, team: team, created_by: user, name: 'Calibration run',
                              description: '<p>Quarterly check of optics</p>',
                              start_datetime: Time.zone.parse('2026-03-10 09:00'),
                              end_datetime: Time.zone.parse('2026-03-10 10:00'),
                              subjects: [microscope, centrifuge]
    end
    let(:data) { JSON.parse(response.body)['data'] }

    before { allow(Repository).to receive(:equipment_booking_enabled?).and_return(enabled) }

    describe 'GET index' do
      let(:action) { get :index, params: params, format: :json }
      let(:params) { { q: 'Calibration', group: 'calendar_events' } }

      it 'returns the event with its items, date, inventory and calendar link' do
        action

        expect(response).to have_http_status(:success)
        expect(data.count).to eq(1)
        attributes = data.first
        expect(attributes['name']).to eq('Calibration run')
        expect(attributes['items']).to include('Zeiss microscope', 'Eppendorf centrifuge')
        expect(attributes['start_at']).to eq(I18n.l(event.start_datetime, format: :full))
        expect(attributes['repository']['name']).to eq('Lab equipment')
        expect(attributes['url']).to include('/equipment_bookings', "repository_id=#{repository.id}", 'date=2026-03-10')
      end

      context 'when the event repeats' do
        before { event.update!(frequency: 'WEEKLY') }

        it 'shows the start time with how often it repeats' do
          action

          expect(data.first['start_at']).to eq("#{I18n.l(event.start_datetime, format: :full)} · Weekly")
        end
      end

      context 'when the event repeats on a custom interval' do
        before { event.update!(frequency: 'CUSTOM', interval: 2, interval_unit: 'WEEKLY') }

        it { action; expect(data.first['start_at']).to end_with(' · Every 2 weeks') }
      end

      context 'when matching the description' do
        let(:params) { { q: 'optics', group: 'calendar_events' } }

        it { action; expect(data.count).to eq(1) }
      end

      context 'when matching an item name' do
        let(:params) { { q: 'centrifuge', group: 'calendar_events' } }

        it { action; expect(data.count).to eq(1) }
      end

      context 'when nothing matches' do
        let(:params) { { q: 'unrelated', group: 'calendar_events' } }

        it { action; expect(data.count).to eq(0) }
      end

      context 'when the event is cancelled' do
        before { event.update_column(:cancelled, true) }

        it { action; expect(data.count).to eq(0) }
      end

      context 'when the user cannot read the inventory' do
        let(:other_team) { create :team, created_by: create(:user) }
        let(:other_repository) { create :repository, team: other_team, created_by: other_team.created_by }
        let!(:event) do
          create :calendar_event, team: other_team, created_by: other_team.created_by, name: 'Calibration run',
                                  subjects: [create(:repository_row, repository: other_repository)]
        end

        it { action; expect(data.count).to eq(0) }
      end

      context "when the inventory is shared with another of the user's teams, not the current one" do
        let(:owner_team) { create :team, created_by: create(:user) }
        let(:shared_team) { create :team, created_by: user }
        let(:shared_repository) { create :repository, team: owner_team, created_by: owner_team.created_by }
        let!(:event) do
          create :calendar_event, team: owner_team, created_by: owner_team.created_by, name: 'Calibration run',
                                  start_datetime: Time.zone.parse('2026-03-10 09:00'),
                                  end_datetime: Time.zone.parse('2026-03-10 10:00'),
                                  subjects: [create(:repository_row, repository: shared_repository)]
        end

        before do
          create :team_shared_object, :read, team: shared_team, shared_object: shared_repository
          create_team_assignment(shared_repository, UserRole.find_predefined_viewer_role || create(:viewer_role), shared_team)
        end

        it 'links to the calendar and shows the team in which the user can open the inventory' do
          action

          expect(data.count).to eq(1)
          expect(user.current_team).not_to eq(shared_team)
          expect(data.first['url']).to include("team=#{shared_team.id}", "repository_id=#{shared_repository.id}")
          expect(data.first['team']['name']).to eq(shared_team.name)
        end
      end

      context 'when equipment booking is disabled' do
        let(:enabled) { false }

        it 'reports the group as disabled' do
          action

          expect(data).to eq([])
          expect(JSON.parse(response.body)['meta']['disabled']).to be(true)
        end
      end

      context 'when filtering by participant' do
        let(:participant) { create :user }
        let(:params) { { q: 'Calibration', group: 'calendar_events', filters: { users: [participant.id] } } }

        it 'matches events the user takes part in' do
          event.users << participant
          action

          expect(data.count).to eq(1)
        end

        it 'skips events the user is not part of' do
          action

          expect(data.count).to eq(0)
        end
      end
    end

    describe 'GET quick' do
      let(:action) { get :quick, params: params, format: :json }

      context 'with the events filter' do
        let(:params) { { query: 'Calibration', filter: 'calendar_events' } }

        it 'returns the event with its inventory breadcrumb and details' do
          action

          expect(response).to have_http_status(:success)
          expect(data.count).to eq(1)
          expect(data.first['type']).to eq('calendar_events')
          attributes = data.first['attributes']
          expect(attributes['breadcrumbs'].map { |b| b['name'] }.last(2)).to eq(['Lab equipment', 'Calibration run'])
          expect(attributes['event_details']['items']).to include('Zeiss microscope')
        end
      end

      context 'without a filter when equipment booking is disabled' do
        let(:enabled) { false }
        let(:params) { { query: 'Calibration' } }

        it { action; expect(data.count).to eq(0) }
      end
    end
  end
end
