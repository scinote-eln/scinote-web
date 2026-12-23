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
    let(:window) { { start_date: 1.day.ago.iso8601, end_date: 2.days.from_now.iso8601 } }
    let(:params) { { event_type: event_type, parent_type: 'Repository', parent_id: repository.id }.merge(window) }
    let(:params_new_event_type) { { event_type: :test, parent_type: 'Repository', parent_id: repository.id }.merge(window) }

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

    it 'returns bad request without a calendar window' do
      get :index, params: params.except(:start_date, :end_date), format: :json

      expect(response).to have_http_status(:bad_request)
    end

    it 'returns bad request for a window longer than three months' do
      get :index, params: params.merge(start_date: 1.day.ago.iso8601, end_date: 4.months.from_now.iso8601), format: :json

      expect(response).to have_http_status(:bad_request)
    end

    it 'returns bad request for a window that ends before it starts' do
      get :index, params: params.merge(start_date: 2.days.from_now.iso8601, end_date: 1.day.ago.iso8601), format: :json

      expect(response).to have_http_status(:bad_request)
    end

    it 'keeps the numeric id of single events' do
      get :index, params: params, format: :json

      expect(response.parsed_body['data'].pluck('id')).to match_array(calendar_events.map { |event| event.id.to_s })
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

    it 'logs a single recurring creation activity for the whole series' do
      expect do
        post :create, params: params.merge(frequency: 'DAILY'), format: :json
      end.to change { Activity.where(type_of: :create_recurring_booking_event).count }.by(1)
      expect(Activity.where(type_of: :calendar_event_created)).to be_empty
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

    it 'logs single event activities' do
      other_user = create :user
      put :update, params: params.merge(name: 'Renamed', user_ids: [other_user.id]), as: :json

      expect(Activity.where(subject_type: 'RepositoryRow').order(:id).pluck(:type_of))
        .to eq %w(calendar_event_updated calendar_event_participant_created)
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

  describe 'recurring event scopes' do
    let(:start) { Time.utc(2030, 1, 6, 10, 0) }
    let!(:series) do
      create :calendar_event, created_by: user, team: team, subject: repository_row, name: 'Weekly',
                              frequency: 'WEEKLY', start_datetime: start, end_datetime: start + 1.hour
    end
    let(:occurrence) { start + 1.week }
    let(:update_params) do
      { id: series.id, subject_id: repository_row.id, subject_type: 'RepositoryRow', name: 'Moved',
        start_datetime: (occurrence + 1.hour).iso8601, end_datetime: (occurrence + 2.hours).iso8601,
        occurrence_start_at: occurrence.iso8601 }
    end

    it 'creates an override with scope this' do
      expect { put :update, params: update_params.merge(scope: 'this'), format: :json }
        .to change(CalendarEvent, :count).by(1)

      expect(response).to have_http_status(:success)
      override = series.exceptions.sole
      expect(response.parsed_body['data']['id'].to_i).to eq override.id
      expect(response.parsed_body['data']['attributes']['recurring_event_id']).to eq series.id
      expect(series.reload.name).to eq 'Weekly'
    end

    it 'returns unprocessable entity for an invalid occurrence' do
      put :update, params: update_params.merge(scope: 'this', occurrence_start_at: (occurrence + 1.minute).iso8601),
                   format: :json

      expect(response).to have_http_status(:unprocessable_entity)
    end

    def index_occurrences(window_start: start, window_end: start + 3.weeks)
      get :index, params: { parent_type: 'Repository', parent_id: repository.id, event_type: event_type,
                            start_date: window_start.iso8601, end_date: window_end.iso8601 }, format: :json

      items = response.parsed_body['data'].map { |item| [item['attributes']['calendar_event_id'], item['attributes']] }
      items.select { |id, _| id == series.id || CalendarEvent.find_by(id: id)&.recurring_event_id == series.id }
    end

    it 'expands the series into occurrences inside the window' do
      occurrences = index_occurrences

      expect(occurrences.map(&:first)).to all(eq series.id)
      expect(response.parsed_body['data'].pluck('id')).to include("#{series.id}-#{occurrence.to_i}")
      expect(occurrences.map { |_, attributes| Time.zone.parse(attributes['start_at_string']) })
        .to eq [start, start + 1.week, start + 2.weeks, start + 3.weeks]
      expect(occurrences.map { |_, attributes| Time.zone.parse(attributes['end_at_string']) })
        .to eq [start + 1.hour, start + 1.week + 1.hour, start + 2.weeks + 1.hour, start + 3.weeks + 1.hour]
      expect(occurrences.second.last).to include('occurrence_start_at' => occurrence.iso8601, 'recurring' => true)
    end

    it 'includes an occurrence that started before the window but ends inside it' do
      occurrences = index_occurrences(window_start: start + 30.minutes, window_end: start + 40.minutes)

      expect(occurrences.map { |_, attributes| attributes['occurrence_start_at'] }).to eq [start.iso8601]
    end

    it 'hides cancelled occurrences, including the first one' do
      delete :destroy, params: { id: series.id, scope: 'this', occurrence_start_at: start.iso8601 }, format: :json
      delete :destroy, params: { id: series.id, scope: 'this', occurrence_start_at: occurrence.iso8601 }, format: :json

      expect(index_occurrences.map { |_, attributes| attributes['occurrence_start_at'] })
        .to eq [(start + 2.weeks).iso8601, (start + 3.weeks).iso8601]
    end

    it 'shows an override once, in place of the occurrence it replaces' do
      put :update, params: update_params.merge(scope: 'this'), format: :json
      override = series.exceptions.sole

      occurrences = index_occurrences
      expect(occurrences.count { |id, _| id == override.id }).to eq 1
      expect(occurrences.find { |id, _| id == override.id }.last)
        .to include('occurrence_start_at' => occurrence.iso8601, 'recurring' => true, 'name' => 'Moved')
      expect(occurrences.select { |id, _| id == series.id }.map { |_, attributes| attributes['occurrence_start_at'] })
        .not_to include(occurrence.iso8601)
    end

    context 'with a full day series' do
      let!(:series) do
        create :calendar_event, created_by: user, team: team, subject: repository_row, name: 'Weekly',
                                frequency: 'WEEKLY', start_datetime: nil, end_datetime: nil,
                                start_date: Date.new(2030, 1, 6), end_date: Date.new(2030, 1, 6)
      end

      it 'expands occurrences with date keys' do
        occurrences = index_occurrences

        expect(response).to have_http_status(:success)
        expect(occurrences.map { |_, attributes| attributes['occurrence_start_at'] })
          .to eq %w(2030-01-06 2030-01-13 2030-01-20 2030-01-27)
      end

      it 'overrides and cancels single days' do
        put :update, params: update_params.merge(scope: 'this', occurrence_start_at: '2030-01-13',
                                                 start_date: '2030-01-14', end_date: '2030-01-14',
                                                 start_datetime: nil, end_datetime: nil), format: :json
        expect(response).to have_http_status(:success)
        delete :destroy, params: { id: series.id, scope: 'this', occurrence_start_at: '2030-01-20' }, format: :json
        expect(response).to have_http_status(:success)

        occurrences = index_occurrences
        expect(occurrences.map { |_, attributes| attributes['occurrence_start_at'] })
          .to match_array %w(2030-01-06 2030-01-13 2030-01-27)
        expect(occurrences.find { |id, _| id != series.id }.last['start_at_string']).to start_with('2030-01-14')
      end
    end

    context 'when the series is in an inventory the user cannot manage' do
      let(:other_user) { create :user }
      let(:other_team) { create :team, created_by: other_user }
      let(:other_repository) { create :repository, team: other_team, created_by: other_user }
      let(:other_repository_row) { create :repository_row, repository: other_repository, created_by: other_user }
      let!(:series) do
        create :calendar_event, created_by: other_user, team: other_team, subject: other_repository_row,
                                name: 'Foreign', frequency: 'WEEKLY', start_datetime: start, end_datetime: start + 1.hour
      end
      let!(:override) do
        create :calendar_event, created_by: user, team: team, subject: repository_row, name: 'Moved here',
                                recurring_event: series, original_start_at: occurrence, frequency: 'ONCE',
                                start_datetime: occurrence, end_datetime: occurrence + 1.hour
      end

      it 'forbids deleting the series through the override' do
        delete :destroy, params: { id: override.id, scope: 'all' }, format: :json

        expect(response).to have_http_status(:forbidden)
        expect(CalendarEvent.exists?(series.id)).to be true
      end

      it 'forbids editing following events through the override' do
        put :update, params: update_params.merge(id: override.id, scope: 'following', occurrence_start_at: nil),
                     format: :json

        expect(response).to have_http_status(:forbidden)
        expect(series.reload.name).to eq 'Foreign'
      end

      it 'still allows changing the override alone' do
        put :update, params: update_params.merge(id: override.id, scope: 'this', occurrence_start_at: nil),
                     format: :json

        expect(response).to have_http_status(:success)
        expect(override.reload.name).to eq 'Moved'
      end
    end

    it 'rejects an unknown scope on delete with errors' do
      delete :destroy, params: { id: series.id, scope: 'some', occurrence_start_at: occurrence.iso8601 }, format: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['errors']).to be_present
      expect(series.reload).to be_persisted
    end

    it 'deletes the whole series with scope all' do
      put :update, params: update_params.merge(scope: 'this'), format: :json

      expect { delete :destroy, params: { id: series.id, scope: 'all', occurrence_start_at: occurrence.iso8601 }, format: :json }
        .to change(CalendarEvent, :count).by(-2)
    end

    describe 'delete with scope' do
      let(:window) { [start, start + 10.weeks] }

      def destroy_occurrence(scope, id: series.id, occurrence_start_at: occurrence)
        delete :destroy, params: { id: id, scope: scope, occurrence_start_at: occurrence_start_at&.iso8601 }, format: :json
      end

      def override_for(occurrence_start)
        put :update, params: update_params.merge(scope: 'this', occurrence_start_at: occurrence_start.iso8601,
                                                 start_datetime: occurrence_start.iso8601,
                                                 end_datetime: (occurrence_start + 1.hour).iso8601), format: :json
        series.exceptions.find_by!(original_start_at: occurrence_start)
      end

      it 'cancels only that occurrence with scope this' do
        destroy_occurrence('this')

        expect(response).to have_http_status(:success)
        exception = series.exceptions.sole
        expect(exception).to be_cancelled
        expect(exception.original_start_at).to eq occurrence
        expect(series.occurrences_between(*window)).not_to include(occurrence)
        expect(series.exceptions.active).to be_empty
      end

      it 'cancels an override without bringing back the original occurrence' do
        override = override_for(occurrence)

        destroy_occurrence('this', id: override.id, occurrence_start_at: nil)

        expect(override.reload).to be_cancelled
        expect(series.occurrences_between(*window)).not_to include(occurrence)
      end

      it 'rejects a time that is not an occurrence' do
        destroy_occurrence('this', occurrence_start_at: occurrence + 1.hour)

        expect(response).to have_http_status(:unprocessable_entity)
        expect(series.exceptions).to be_empty
      end

      it 'ends the series before the occurrence and drops later exceptions with scope following' do
        earlier = override_for(start + 1.week)
        override_for(start + 4.weeks)

        destroy_occurrence('following', occurrence_start_at: start + 2.weeks)

        expect(series.reload.occurrences_between(*window)).to eq [start]
        expect(series.exceptions).to contain_exactly(earlier)
      end

      it 'deletes the whole series from the first occurrence with scope following' do
        override_for(start + 1.week)

        expect { destroy_occurrence('following', occurrence_start_at: start) }.to change(CalendarEvent, :count).by(-2)
        expect(CalendarEvent.exists?(series.id)).to be false
      end

      context 'with a series limited by count' do
        let!(:series) do
          create :calendar_event, created_by: user, team: team, subject: repository_row, name: 'Weekly',
                                  frequency: 'CUSTOM', interval: 1, interval_unit: 'WEEKLY', repeat_count: 5,
                                  start_datetime: start, end_datetime: start + 1.hour
        end

        it 'converts the end to a date with scope following' do
          destroy_occurrence('following', occurrence_start_at: start + 2.weeks)

          series.reload
          expect(series.repeat_count).to be_nil
          expect(series.repeat_until.to_date).to eq (start + 1.week).to_date
          expect(series).to be_valid
        end
      end
    end

    describe 'activities' do
      let(:kept_user) { create :user }
      let(:removed_user) { create :user }
      let(:added_users) { create_list :user, 2 }

      before { series.update!(user_ids: [kept_user.id, removed_user.id]) }

      def activity_types
        Activity.where(subject_type: 'RepositoryRow').order(:id).pluck(:type_of)
      end

      {
        'this' => %w(update_booking_event_occurrence add_user_to_booking_event_occurrence
                     remove_user_from_booking_event_occurrence delete_booking_event_occurrence),
        'following' => %w(update_following_booking_events add_user_to_following_booking_events
                          remove_user_from_following_booking_events delete_following_booking_events),
        'all' => %w(update_booking_event_series add_user_to_booking_event_series
                    remove_user_from_booking_event_series delete_booking_event_series)
      }.each do |scope, (updated, added, removed, deleted)|
        it "logs one activity per changed user with scope #{scope}" do
          put :update, params: update_params.merge(scope: scope,
                                                   user_ids: [kept_user.id, *added_users.map(&:id)]),
                       as: :json

          expect(response).to have_http_status(:success)
          expect(activity_types).to eq [updated, added, added, removed]
          expect(Activity.where(type_of: added).map { |a| a.message_items['user_target']['id'].to_i })
            .to match_array(added_users.map(&:id))
          expect(Activity.find_by(type_of: removed).message_items['user_target']['id'].to_i)
            .to eq removed_user.id
        end

        it "logs a scoped deletion activity with scope #{scope}" do
          delete :destroy, params: { id: series.id, scope: scope, occurrence_start_at: occurrence.iso8601 },
                           format: :json

          expect(response).to have_http_status(:success)
          expect(activity_types).to eq [deleted]
        end
      end

      it 'logs this and following when updating following from the first occurrence' do
        put :update, params: update_params.merge(scope: 'following', occurrence_start_at: start.iso8601,
                                                 start_datetime: (start + 1.hour).iso8601,
                                                 end_datetime: (start + 2.hours).iso8601,
                                                 user_ids: [kept_user.id, removed_user.id]),
                     as: :json

        expect(response).to have_http_status(:success)
        expect(activity_types).to eq %w(update_following_booking_events)
      end
    end
  end

  describe 'notifications' do
    let(:start) { Time.utc(2030, 1, 6, 10, 0) }
    let(:person) { create :user }
    let(:added_user) { create :user }
    let(:removed_user) { create :user }
    let(:notified) { [] }
    let!(:series) do
      create :calendar_event, created_by: user, team: team, subject: repository_row, name: 'Weekly',
                              frequency: 'WEEKLY', start_datetime: start, end_datetime: start + 1.hour,
                              user_ids: [person.id, removed_user.id]
    end
    let(:occurrence) { start + 1.week }
    let(:update_params) do
      { id: series.id, subject_id: repository_row.id, subject_type: 'RepositoryRow', name: 'Moved',
        start_datetime: (occurrence + 1.hour).iso8601, end_datetime: (occurrence + 2.hours).iso8601,
        occurrence_start_at: occurrence.iso8601, user_ids: [person.id, added_user.id] }
    end

    before do
      allow(CreateNotificationFromActivityJob).to receive(:perform_later) { |activity| notified << activity }
    end

    def notified_types
      notified.map(&:type_of)
    end

    it 'notifies people of a new event once, with the created activity only' do
      post :create, params: { subject_id: repository_row.id, subject_type: 'RepositoryRow', name: 'New',
                              start_datetime: start.iso8601, end_datetime: (start + 1.hour).iso8601,
                              event_type: :equipment_booking, user_ids: [person.id, user.id] }, as: :json

      expect(response).to have_http_status(:success)
      expect(notified_types).to eq %w(calendar_event_created)
      expect(notified.sole.message_items['participant_user_ids'].split(',').map(&:to_i))
        .to contain_exactly(person.id, user.id)
      expect(Activity.where(type_of: 'calendar_event_participant_created').count).to eq 2
    end

    it 'notifies people of a new recurring event once for the whole series' do
      post :create, params: { subject_id: repository_row.id, subject_type: 'RepositoryRow', name: 'New',
                              start_datetime: start.iso8601, end_datetime: (start + 1.hour).iso8601,
                              frequency: 'DAILY', event_type: :equipment_booking, user_ids: [person.id] }, as: :json

      expect(response).to have_http_status(:success)
      expect(notified_types).to eq %w(create_recurring_booking_event)
    end

    {
      'this' => %w(update_booking_event_occurrence add_user_to_booking_event_occurrence),
      'following' => %w(update_following_booking_events add_user_to_following_booking_events),
      'all' => %w(update_booking_event_series add_user_to_booking_event_series)
    }.each do |scope, (updated, added)|
      it "sends nothing on update with scope #{scope} when the editor chose not to send" do
        put :update, params: update_params.merge(scope: scope, notify: false), as: :json

        expect(response).to have_http_status(:success)
        expect(notified).to be_empty
      end

      it "notifies kept people of the update and added people of the addition with scope #{scope}" do
        put :update, params: update_params.merge(scope: scope, notify: true), as: :json

        expect(response).to have_http_status(:success)
        expect(notified_types).to eq [updated, added]
        expect(notified.first.message_items['participant_user_ids']).to eq person.id.to_s
        expect(notified.second.message_items['user_target']['id'].to_i).to eq added_user.id
      end
    end

    %w(this following all).each do |scope|
      it "sends nothing on delete with scope #{scope} when the editor chose not to send" do
        delete :destroy, params: { id: series.id, scope: scope, occurrence_start_at: occurrence.iso8601 }, format: :json

        expect(response).to have_http_status(:success)
        expect(notified).to be_empty
      end
    end

    {
      'this' => 'delete_booking_event_occurrence',
      'following' => 'delete_following_booking_events',
      'all' => 'delete_booking_event_series'
    }.each do |scope, deleted|
      it "notifies the people on the event once of the deletion with scope #{scope}" do
        delete :destroy, params: { id: series.id, scope: scope, occurrence_start_at: occurrence.iso8601, notify: true },
                         format: :json

        expect(response).to have_http_status(:success)
        expect(notified_types).to eq [deleted]
        expect(notified.sole.message_items['participant_user_ids'].split(',').map(&:to_i))
          .to contain_exactly(person.id, removed_user.id)
      end
    end

    it 'notifies the people of a deleted single event' do
      event = calendar_events.first
      event.update!(user_ids: [person.id])

      delete :destroy, params: { id: event.id, notify: true }, format: :json

      expect(response).to have_http_status(:success)
      expect(notified_types).to eq %w(calendar_event_deleted)
    end

    it 'still notifies mentioned users when the editor chose not to send' do
      expect(GeneralNotification).to receive(:send_notifications)
        .with(hash_including(type: :smart_annotation_added, user_id: person.id))

      put :update, params: update_params.merge(scope: 'all', notify: false,
                                               description: "Hi [@#{person.full_name}~#{person.id.base62_encode}]"),
                   as: :json

      expect(response).to have_http_status(:success)
      expect(notified).to be_empty
    end
  end

  describe 'overlap checks' do
    include ActiveSupport::Testing::TimeHelpers

    let(:start) { Time.utc(2030, 1, 7, 10, 0) }
    let(:free_row) { create :repository_row, repository: repository }
    let(:booked_row) { create :repository_row, repository: repository }
    let!(:booking) do
      create :calendar_event, created_by: user, team: team, subject: booked_row, name: 'Booked',
                              start_datetime: start, end_datetime: start + 1.hour
    end
    let(:event_params) do
      { name: 'New', subject_ids: [booked_row.id, free_row.id], subject_type: 'RepositoryRow',
        event_type: event_type, event_sub_type: 'usage',
        start_datetime: (start + 30.minutes).iso8601, end_datetime: (start + 90.minutes).iso8601 }
    end

    around { |example| travel_to(Time.utc(2030, 1, 1, 8, 0)) { example.run } }

    describe 'POST check_create_overlaps' do
      it 'returns only the items booked at the same time' do
        expect { post :check_create_overlaps, params: event_params, format: :json }
          .not_to change(CalendarEvent, :count)

        expect(response).to have_http_status(:success)
        expect(response.parsed_body['data'])
          .to eq [{ 'id' => booked_row.id, 'name' => booked_row.name, 'code' => booked_row.code }]
      end

      it 'returns no items for a back-to-back event' do
        post :check_create_overlaps, params: event_params.merge(start_datetime: (start + 1.hour).iso8601,
                                                                end_datetime: (start + 2.hours).iso8601),
                                     format: :json

        expect(response.parsed_body['data']).to be_empty
      end

      it 'returns unprocessable entity for an invalid event' do
        post :check_create_overlaps, params: event_params.merge(frequency: 'YEARLY'), format: :json

        expect(response).to have_http_status(:unprocessable_entity)
      end

      context 'when an item is in an inaccessible inventory' do
        let(:other_user) { create :user }
        let(:other_team) { create :team, created_by: other_user }
        let(:other_repository) { create :repository, team: other_team, created_by: other_user }
        let(:other_row) { create :repository_row, repository: other_repository, created_by: other_user }

        it 'returns forbidden' do
          post :check_create_overlaps, params: event_params.merge(subject_ids: [other_row.id]), format: :json

          expect(response).to have_http_status(:forbidden)
        end
      end
    end

    describe 'POST check_update_overlaps' do
      let!(:series) do
        create :calendar_event, created_by: user, team: team, subject: free_row, name: 'Weekly',
                                frequency: 'WEEKLY', start_datetime: start - 2.days, end_datetime: start - 2.days + 1.hour
      end
      let(:occurrence) { start - 2.days + 1.week }
      let(:moved_start) { start + 1.week }
      let(:update_params) do
        event_params.merge(id: series.id, subject_ids: [free_row.id, booked_row.id], name: 'Moved',
                           start_datetime: moved_start.iso8601, end_datetime: (moved_start + 1.hour).iso8601,
                           occurrence_start_at: occurrence.iso8601)
      end

      def snapshot
        CalendarEvent.order(:id).map { |event| event.attributes.except('updated_at') }
      end

      it 'does not report the event against its own series' do
        post :check_update_overlaps, params: update_params.merge(subject_ids: [free_row.id], scope: 'all',
                                                                 start_datetime: (start - 2.days).iso8601,
                                                                 end_datetime: (start - 2.days + 1.hour).iso8601),
                                     format: :json

        expect(response).to have_http_status(:success)
        expect(response.parsed_body['data']).to be_empty
      end

      it 'checks only the edited occurrence with scope this' do
        post :check_update_overlaps, params: update_params.merge(scope: 'this'), format: :json

        expect(response.parsed_body['data']).to be_empty
      end

      it 'checks the whole series with scope all' do
        post :check_update_overlaps, params: update_params.merge(scope: 'all'), format: :json

        expect(response.parsed_body['data'].pluck('id')).to eq [booked_row.id]
      end

      %w(this following all).each do |scope|
        it "leaves the database unchanged with scope #{scope}" do
          before = snapshot
          subject_rows = CalendarEventSubject.order(:id).pluck(:calendar_event_id, :subject_id)

          post :check_update_overlaps, params: update_params.merge(scope: scope), format: :json

          expect(response).to have_http_status(:success)
          expect(snapshot).to eq before
          expect(CalendarEventSubject.order(:id).pluck(:calendar_event_id, :subject_id)).to eq subject_rows
        end
      end

      it 'returns unprocessable entity for an invalid occurrence' do
        post :check_update_overlaps, params: update_params.merge(scope: 'this',
                                                                 occurrence_start_at: (occurrence + 1.minute).iso8601),
                                     format: :json

        expect(response).to have_http_status(:unprocessable_entity)
      end
    end
  end

  describe 'GET search' do
    let!(:calendar_events) do
      %w(Alpha Beta Gamma).each_with_index.map do |name, i|
        create :calendar_event, created_by: user, team: team, subject: repository_row, name: name,
                                start_datetime: (i + 1).days.from_now, end_datetime: (i + 1).days.from_now + 1.hour
      end
    end

    it 'returns upcoming events with the cursor of the next page' do
      stub_const('Constants::INFINITE_SCROLL_LIMIT', 2)

      get :search, format: :json

      body = response.parsed_body
      expect(response).to have_http_status(:success)
      expect(body['data'].map { |event| event['attributes']['name'] }).to eq %w(Alpha Beta)
      expect(body['data'].first['attributes']['subjects'].first['repository_id']).to eq repository.id
      expect(body['meta']['next_cursor']).to be_present

      get :search, params: { cursor: body['meta']['next_cursor'] }, format: :json

      body = response.parsed_body
      expect(body['data'].map { |event| event['attributes']['name'] }).to eq %w(Gamma)
      expect(body['meta']['next_cursor']).to be_nil
    end

    it 'filters by query' do
      get :search, params: { query: 'beta' }, format: :json

      expect(response.parsed_body['data'].map { |event| event['attributes']['name'] }).to eq %w(Beta)
    end

    it 'returns not found when equipment booking is disabled' do
      allow(Repository).to(receive(:equipment_booking_enabled?)).and_return(false)

      get :search, format: :json

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'DELETE destroy' do
    let(:params) { { id: calendar_events.first.id } }
    let(:action) { delete :destroy, params: params }

    it 'destroys' do
      expect { action }.to change(CalendarEvent, :count).by(-1)
      expect(response).to have_http_status(:success)
    end

    it 'logs a single event deletion activity' do
      action

      expect(Activity.where(subject_type: 'RepositoryRow').pluck(:type_of)).to eq %w(calendar_event_deleted)
    end

    it 'incorrect id' do
      delete :destroy, format: :json, params: { id: -1 }
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'shared inventories' do
    let(:owner) { create :user }
    let(:owner_team) { create :team, created_by: owner }
    let(:shared_repository) { create :repository, team: owner_team, created_by: owner }
    let(:shared_row) { create :repository_row, repository: shared_repository, created_by: owner }
    let(:start) { 2.days.from_now.change(usec: 0) }
    let!(:owner_booking) do
      create :calendar_event, created_by: owner, team: owner_team, subject: shared_row, name: 'Owner booking',
                              start_datetime: start, end_datetime: start + 1.hour
    end
    let(:booking_params) do
      { subject_ids: [shared_row.id], subject_type: 'RepositoryRow', name: 'Shared team booking',
        event_type: :equipment_booking, start_datetime: (start + 30.minutes).iso8601,
        end_datetime: (start + 90.minutes).iso8601 }
    end
    let(:index_params) do
      { event_type: :equipment_booking, parent_type: 'Repository', parent_id: shared_repository.id,
        start_date: 1.day.from_now.iso8601, end_date: 3.days.from_now.iso8601 }
    end

    # Shares the other team's inventory with the user's current team
    def share_with_current_team(level)
      role = if level == :write
               UserRole.find_predefined_normal_user_role || create(:normal_user_role)
             else
               UserRole.find_predefined_viewer_role || create(:viewer_role)
             end
      create :team_shared_object, level, team: team, shared_object: shared_repository
      create_team_assignment(shared_repository, role, team)
    end

    context 'with write sharing' do
      before { share_with_current_team(:write) }

      it "lists the owner team's bookings in the calendar" do
        get :index, params: index_params, format: :json

        expect(response).to have_http_status(:success)
        expect(response.parsed_body['data'].pluck('id')).to include(owner_booking.id.to_s)
      end

      it 'creates a booking on the shared item' do
        expect { post :create, params: booking_params, as: :json }.to change(CalendarEvent, :count).by(1)

        expect(response).to have_http_status(:success)
        expect(CalendarEvent.last.subjects).to contain_exactly(shared_row)
      end

      it "updates the owner team's booking" do
        put :update, params: { id: owner_booking.id, subject_id: shared_row.id, subject_type: 'RepositoryRow',
                               name: 'Renamed' }, as: :json

        expect(response).to have_http_status(:success)
        expect(owner_booking.reload.name).to eq 'Renamed'
      end

      it "deletes the owner team's booking" do
        delete :destroy, params: { id: owner_booking.id }, format: :json

        expect(response).to have_http_status(:success)
        expect(CalendarEvent.exists?(owner_booking.id)).to be false
      end

      it "reports the item when the owner team already booked it at that time" do
        post :check_create_overlaps, params: booking_params, format: :json

        expect(response).to have_http_status(:success)
        expect(response.parsed_body['data'].pluck('id')).to eq [shared_row.id]
      end
    end

    context 'with read-only sharing' do
      before { share_with_current_team(:read) }

      it "lists the owner team's bookings in the calendar" do
        get :index, params: index_params, format: :json

        expect(response).to have_http_status(:success)
        expect(response.parsed_body['data'].pluck('id')).to include(owner_booking.id.to_s)
      end

      it 'shows a booking' do
        get :show, params: { id: owner_booking.id }, format: :json

        expect(response).to have_http_status(:success)
      end

      it 'forbids creating a booking' do
        expect { post :create, params: booking_params, as: :json }.not_to change(CalendarEvent, :count)
        expect(response).to have_http_status(:forbidden)
      end

      it 'forbids updating a booking' do
        put :update, params: { id: owner_booking.id, subject_id: shared_row.id, subject_type: 'RepositoryRow',
                               name: 'Renamed' }, as: :json

        expect(response).to have_http_status(:forbidden)
        expect(owner_booking.reload.name).to eq 'Owner booking'
      end

      it 'forbids deleting a booking' do
        delete :destroy, params: { id: owner_booking.id }, format: :json

        expect(response).to have_http_status(:forbidden)
        expect(CalendarEvent.exists?(owner_booking.id)).to be true
      end

      it 'forbids checking overlaps for a new booking' do
        post :check_create_overlaps, params: booking_params, format: :json

        expect(response).to have_http_status(:forbidden)
      end

      it 'forbids checking overlaps for an edited booking' do
        post :check_update_overlaps, params: booking_params.merge(id: owner_booking.id), format: :json

        expect(response).to have_http_status(:forbidden)
      end
    end

    describe 'event search' do
      before { share_with_current_team(:read) }

      def found_names
        get :search, format: :json
        response.parsed_body['data'].map { |event| event['attributes']['name'] }
      end

      it 'finds bookings on the shared inventory only while it is shared' do
        expect(found_names).to include('Owner booking')

        shared_repository.team_shared_objects.destroy_all
        shared_repository.team_assignments.where(team: team).destroy_all

        expect(found_names).not_to include('Owner booking')
      end
    end
  end
end
