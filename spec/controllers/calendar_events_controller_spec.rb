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

  describe 'POST create with multiple items' do
    let(:second_row) { create :repository_row, repository: repository }
    let(:base_params) do
      {
        subject_type: 'RepositoryRow',
        name: 'Shared booking',
        start_datetime: DateTime.now + 1.day,
        end_datetime: DateTime.now + 2.days,
        event_type: :equipment_booking
      }
    end

    it 'assigns all items and logs a single activity' do
      expect do
        post :create, params: base_params.merge(subject_ids: [repository_row.id, second_row.id]), format: :json
      end.to change(Activity.where(type_of: :calendar_event_created), :count).by(1)

      expect(response).to have_http_status(:success)
      expect(CalendarEvent.last.subjects).to contain_exactly(repository_row, second_row)
      expect(response.parsed_body.dig('data', 'attributes', 'subjects').pluck('id'))
        .to eq [repository_row.id, second_row.id].sort
    end

    it 'rejects items from different inventories' do
      other_repository = create :repository, team: team, created_by: user
      foreign_row = create :repository_row, repository: other_repository

      expect do
        post :create, params: base_params.merge(subject_ids: [repository_row.id, foreign_row.id]), format: :json
      end.not_to change(CalendarEvent, :count)
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'rejects an event without items' do
      post :create, params: base_params.merge(subject_ids: []), format: :json

      expect(response).to have_http_status(:unprocessable_entity)
    end
  end

  describe 'PUT update with multiple items' do
    let(:second_row) { create :repository_row, repository: repository }
    let(:event) { calendar_events.first }

    it 'keeps the event when all items are swapped' do
      put :update, params: { id: event.id, subject_type: 'RepositoryRow', subject_ids: [second_row.id] }, format: :json

      expect(response).to have_http_status(:success)
      expect(event.reload.subjects).to contain_exactly(second_row)
    end

    it 'replaces the assigned items' do
      put :update, params: { id: event.id, subject_type: 'RepositoryRow', subject_ids: [repository_row.id, second_row.id] },
                   format: :json

      expect(response).to have_http_status(:success)
      expect(event.reload.subjects).to contain_exactly(repository_row, second_row)
    end

    it 'rejects items from different inventories' do
      other_repository = create :repository, team: team, created_by: user
      foreign_row = create :repository_row, repository: other_repository

      put :update, params: { id: event.id, subject_type: 'RepositoryRow', subject_ids: [repository_row.id, foreign_row.id] },
                   format: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(event.reload.subjects).to contain_exactly(repository_row)
    end
  end

  describe 'POST create with recurrence' do
    let(:start_at) { DateTime.now + 1.days }
    let(:params) do
      {
        subject_id: repository_row.id,
        subject_type: 'RepositoryRow',
        start_datetime: start_at,
        end_datetime: start_at + 1.hour,
        event_type: :equipment_booking
      }
    end

    %w(DAILY WEEKLY MONTHLY).each do |frequency|
      it "creates a #{frequency} event without custom fields and exposes them in the response" do
        post :create, params: params.merge(frequency: frequency), format: :json

        expect(response).to have_http_status(:success)
        attributes = response.parsed_body.dig('data', 'attributes')
        expect(attributes).to include('frequency' => frequency, 'interval' => nil, 'interval_unit' => nil)
      end
    end

    it 'creates a custom event ending after N occurrences' do
      post :create, params: params.merge(frequency: 'CUSTOM', interval: 2, interval_unit: 'WEEKLY',
                                         repeat_count: 5),
                    format: :json

      expect(response).to have_http_status(:success)
      event = CalendarEvent.last
      expect(event).to have_attributes(frequency: 'CUSTOM', interval: 2, interval_unit: 'WEEKLY',
                                       repeat_count: 5, repeat_until: nil)
    end

    it 'creates a custom event ending on a date' do
      until_date = (start_at + 1.month).to_date
      post :create, params: params.merge(frequency: 'CUSTOM', interval: 1, interval_unit: 'MONTHLY',
                                         repeat_until: until_date.to_s),
                    format: :json

      expect(response).to have_http_status(:success)
      expect(CalendarEvent.last.repeat_until.to_date).to eq until_date
    end

    it 'rejects custom recurrence fields on a non-custom frequency' do
      post :create, params: params.merge(frequency: 'DAILY', interval: 3, interval_unit: 'DAILY'), format: :json

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'rejects an end date combined with an occurrence count' do
      post :create, params: params.merge(frequency: 'CUSTOM', interval: 2, interval_unit: 'WEEKLY',
                                         repeat_count: 5, repeat_until: (start_at + 1.month).to_date.to_s),
                    format: :json

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'rejects an invalid interval' do
      post :create, params: params.merge(frequency: 'CUSTOM', interval: 0, interval_unit: 'MONTHLY'), format: :json

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'rejects an end date before the event start' do
      post :create, params: params.merge(frequency: 'CUSTOM', interval: 1, interval_unit: 'MONTHLY',
                                         repeat_until: (start_at - 2.days).to_date.to_s),
                    format: :json

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'logs a single creation activity for the whole series' do
      expect do
        post :create, params: params.merge(frequency: 'DAILY'), format: :json
      end.to change { Activity.where(type_of: :calendar_event_created).count }.by(1)
    end
  end

  describe 'GET index with recurring events' do
    let(:params) { { event_type: event_type, parent_type: 'Repository', parent_id: repository.id } }
    let!(:recurring_event) do
      create :calendar_event, :recurring, created_by: user, team: team, subject: repository_row,
                                          start_datetime: 3.months.ago, end_datetime: 3.months.ago + 1.hour
    end

    it 'returns a recurring event that started before the requested window' do
      get :index, params: params.merge(start_date: 1.day.ago.to_s, end_date: 1.day.from_now.to_s), format: :json

      ids = response.parsed_body['data'].map { |event| event['id'].to_i }
      expect(ids).to include(recurring_event.id)
    end
  end

  describe 'PUT update' do
    let(:action) { put :update, params: params, format: :json }
    let(:params) do
      {
        id: CalendarEvent.last.id,
        start_datetime: DateTime.now,
        subject_id: CalendarEvent.last.subjects.first.id,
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
      get :update, format: :json, params: { id: -1, subject_id: CalendarEvent.last.subjects.first.id, subject_type: 'RepositoryRow' }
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
        expect(event.reload.subjects).to contain_exactly(repository_row)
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
