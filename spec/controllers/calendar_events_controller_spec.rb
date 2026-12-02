# frozen_string_literal: true

require 'rails_helper'

describe CalendarEventsController, type: :controller do
  login_user

  let!(:user) { controller.current_user }
  let!(:team) { create :team, created_by: user }
  let(:repository) { create :repository, team: team, created_by: user }
  let(:repository_row) { create :repository_row, repository: repository }
  let(:event_type) { :equipment_booking }
  let!(:calendar_events) { create_list(:calendar_event, 10, created_by: user, team: team, subject: repository_row, event_type: event_type) }


  before do
    allow(Repository).to(receive(:equipment_booking_enabled?)).and_return(true)
  end

  describe '#index' do
    let(:params) { { event_type: event_type, parent_type: 'Repository', parent_id: repository.id } }
    let(:params_new_event_type) { { event_type: :test, parent_type: 'Repository', parent_id: repository.id } }

    it 'returns success response with correct event type' do
      get :index, params: params, format: :json
      expect(response).to have_http_status(:success)

      response_body = JSON.parse(response.body)

      expect(response).to have_http_status(:success)
      expect(response.content_type).to eq('application/json; charset=utf-8')
      expect(response_body['data'].length).to eq 10
    end

    it 'returns success response with event type that do not belong to any event' do
      get :index, params: params_new_event_type, format: :json
      expect(response).to have_http_status(:success)

      response_body = JSON.parse(response.body)

      expect(response).to have_http_status(:success)
      expect(response.content_type).to eq('application/json; charset=utf-8')
      expect(response_body['data'].length).to eq 0
    end

    context 'when inventory is archived' do
      before { repository.archive!(user) }

      it 'returns no events' do
        get :index, params: params, format: :json

        expect(response).to have_http_status(:success)
        expect(response.parsed_body['data']).to be_empty
      end
    end

    context 'when item is archived' do
      let(:archived_repository_row) { create :repository_row, :archived, repository: repository }

      before do
        create_list(:calendar_event, 2, created_by: user, team: team, subject: archived_repository_row, event_type: event_type)
      end

      it 'returns only events of active items' do
        get :index, params: params, format: :json

        expect(response).to have_http_status(:success)
        response_ids = response.parsed_body['data'].map { |event| event['id'].to_i }
        expect(response_ids).to match_array(calendar_events.map(&:id))
      end
    end
  end

  describe '#show' do
    it 'unsuccessful response with non existing id' do
      get :show, format: :json, params: { id: -1 }
      expect(response).to have_http_status(:not_found)
    end

    it 'successful response' do
      get :show, format: :json, params: { id: CalendarEvent.last.id }
      expect(response).to have_http_status(:success)
      expect(response.content_type).to eq('application/json; charset=utf-8')
      response_body = JSON.parse(response.body)
      expect(response_body['data']).to match(
        JSON.parse(
          ActiveModelSerializers::SerializableResource
            .new(CalendarEvent.last, serializer:  CalendarEventSerializer)
            .to_json
        )['data']
      )
    end
  end

   describe 'POST create' do
    let(:params) {
      {
        subject_id: repository_row.id,
        subject_type: 'RepositoryRow',
        start_datetime: DateTime.now + 1.days,
        end_datetime: DateTime.now + 5.days,
        event_type: :equipment_booking,
        metadata: { test: Faker::Name.unique.name }
      }
    }
    let(:action) { post :create, params: params, format: :json }

    it 'returns success response' do
      action
      expect(response).to have_http_status(:success)
      expect(response.media_type).to eq 'application/json'
      response_body = JSON.parse(response.body)
      expect(response_body['data']).to match(
        JSON.parse(
          ActiveModelSerializers::SerializableResource
            .new(CalendarEvent.last, serializer:  CalendarEventSerializer)
            .to_json
        )['data']
      )
    end
  end

  describe 'PUT update' do
    let(:action) { put :update, params: params, format: :json }
    let(:params) do
      {
        id: CalendarEvent.last.id,
        start_datetime: DateTime.now,
        subject_id: CalendarEvent.last.subject.id,
        subject_type: 'RepositoryRow'
      }
    end

    it 'returns success response' do
      action
      expect(response).to have_http_status(:success)
      expect(response.media_type).to eq 'application/json'
      response_body = JSON.parse(response.body)
      expect(response_body['data']).to match(
        JSON.parse(
          ActiveModelSerializers::SerializableResource
            .new(CalendarEvent.last, serializer:  CalendarEventSerializer)
            .to_json
        )['data']
      )
    end

    it 'incorrect id' do
      get :update, format: :json, params: { id: -1, subject_id: CalendarEvent.last.subject.id, subject_type: 'RepositoryRow' }
      expect(response).to have_http_status(:not_found)
    end

    context 'when re-pointing the booking to an item in an inaccessible inventory' do
      let(:other_user) { create :user }
      let(:other_team) { create :team, created_by: other_user }
      let(:other_repository) { create :repository, team: other_team, created_by: other_user }
      let(:other_repository_row) { create :repository_row, repository: other_repository, created_by: other_user }
      let(:params) do
        {
          id: CalendarEvent.last.id,
          start_datetime: DateTime.now,
          subject_id: other_repository_row.id,
          subject_type: 'RepositoryRow'
        }
      end

      it 'returns forbidden and keeps the original subject' do
        event = CalendarEvent.last
        action
        expect(response).to have_http_status(:forbidden)
        expect(response.body).not_to include(other_repository_row.name)
        expect(event.reload.subject).to eq repository_row
      end
    end
  end

  describe 'DELETE destroy' do
    let(:params) { { id: calendar_events.first.id } }
    let(:action) { delete :destroy, params: params }

    it 'destroys' do
      expect { action }.to change(CalendarEvent, :count).by(-1)
      expect(response).to have_http_status(:success)
    end

    it 'incorrect id' do
      delete :destroy, format: :json, params: { id: -1 }
      expect(response).to have_http_status(:not_found)
    end
  end

end
