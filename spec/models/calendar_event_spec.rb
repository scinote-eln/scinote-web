# frozen_string_literal: true

require 'rails_helper'

describe CalendarEvent, type: :model do
  let(:calendar_event) { build :calendar_event }

  it 'is valid' do
    expect(calendar_event).to be_valid
  end

  it 'should be of class CalendarEvent' do
    expect(subject.class).to eq CalendarEvent
  end

  describe 'Database table' do
    it { should have_db_column :team_id }
    it { should have_db_column :created_at }
    it { should have_db_column :updated_at }
    it { should have_db_column :created_by_id }
    it { should have_db_column :metadata }
    it { should have_db_column :event_type }
    it { should have_db_column :end_datetime }
    it { should have_db_column :start_datetime }
    it { should have_db_column :start_date }
    it { should have_db_column :end_date }
    it { should have_db_column :subject_id }
    it { should have_db_column :subject_type }
  end

  describe 'Relations' do
    it { should belong_to(:created_by).class_name('User') }
    it { should belong_to(:team).class_name('Team') }
    it { should belong_to(:subject) }
    it { should have_many :calendar_event_participants }
    it { should have_many :users }
  end

  describe "polymorphic subject and connected destroys" do
    let(:repository_row) { create(:repository_row) }
    let(:user) { create(:user) }
    let(:team) { create(:team) }

    it "can belong to a RepositoryRow" do
      event = CalendarEvent.create!(subject: repository_row, team: team, created_by: user, event_type: :equipment_booking)

      expect(event.subject).to eq(repository_row)
      expect(event.subject_type).to eq("RepositoryRow")
    end

    it "destroys associated team" do
      event = CalendarEvent.create!(subject: repository_row, team: team, created_by: user, event_type: :equipment_booking)
      expect { team.destroy }.to change(CalendarEvent, :count).by(-1)
    end

     it "destroys associated subject" do
      event = CalendarEvent.create!(subject: repository_row, team: team, created_by: user, event_type: :equipment_booking)
      expect { repository_row.destroy }.to change(CalendarEvent, :count).by(-1)
    end
  end

  describe 'recurrence' do
    let(:start) { Time.utc(2030, 1, 31, 10, 0) }
    let(:event) do
      build :calendar_event, start_datetime: start, end_datetime: start + 1.hour, frequency: frequency,
                             interval: interval, interval_unit: interval_unit,
                             repeat_count: repeat_count, repeat_until: repeat_until
    end
    let(:frequency) { 'CUSTOM' }
    let(:interval) { 1 }
    let(:interval_unit) { 'MONTHLY' }
    let(:repeat_count) { nil }
    let(:repeat_until) { nil }

    it 'is valid with default custom values' do
      expect(event).to be_valid
    end

    context 'with an interval below 1' do
      let(:interval) { 0 }

      it { expect(event).not_to be_valid }
    end

    context 'with a repeat_until before the start' do
      let(:repeat_until) { start - 1.day }

      it { expect(event).not_to be_valid }
    end

    context 'with a repeat_until on the start day' do
      let(:repeat_until) { start }

      it { expect(event).to be_valid }
    end

    context 'with an unknown frequency' do
      let(:frequency) { 'HOURLY' }

      it { expect(event).not_to be_valid }
    end

    describe '#occurrences_between' do
      let(:window_start) { Time.utc(2030, 1, 1) }
      let(:window_end) { Time.utc(2030, 6, 1) }

      it 'does not drift on month ends' do
        expect(event.occurrences_between(window_start, window_end).map(&:to_date))
          .to eq [Date.new(2030, 1, 31), Date.new(2030, 2, 28), Date.new(2030, 3, 31),
                  Date.new(2030, 4, 30), Date.new(2030, 5, 31)]
      end

      context 'with a repeat_count' do
        let(:repeat_count) { 2 }

        it('stops after N occurrences') { expect(event.occurrences_between(window_start, window_end).size).to eq 2 }
      end

      context 'with a repeat_until' do
        let(:repeat_until) { Time.utc(2030, 3, 31) }

        it('includes the end day') { expect(event.occurrences_between(window_start, window_end).size).to eq 3 }
      end

      context 'with a weekly custom interval' do
        let(:interval) { 2 }
        let(:interval_unit) { 'WEEKLY' }

        it 'repeats every two weeks' do
          result = event.occurrences_between(Time.utc(2030, 1, 31), Time.utc(2030, 3, 1))
          expect(result.map(&:to_date)).to eq [Date.new(2030, 1, 31), Date.new(2030, 2, 14), Date.new(2030, 2, 28)]
        end
      end

      context 'with a daily event' do
        let(:frequency) { 'DAILY' }

        it 'only returns occurrences inside the window' do
          result = event.occurrences_between(Time.utc(2030, 2, 2), Time.utc(2030, 2, 4, 23))
          expect(result.map(&:to_date)).to eq [Date.new(2030, 2, 2), Date.new(2030, 2, 3), Date.new(2030, 2, 4)]
        end
      end

      context 'with a one-time event' do
        let(:frequency) { 'ONCE' }

        it 'returns only the event start' do
          expect(event.occurrences_between(window_start, window_end)).to eq [start]
        end
      end

      context 'with a full-day event' do
        let(:event) do
          build :calendar_event, start_datetime: nil, end_datetime: nil, start_date: Date.new(2030, 1, 31),
                                 end_date: Date.new(2030, 1, 31), frequency: 'WEEKLY'
        end

        it 'returns dates' do
          expect(event.occurrences_between(window_start, Time.utc(2030, 2, 15)))
            .to eq [Date.new(2030, 1, 31), Date.new(2030, 2, 7), Date.new(2030, 2, 14)]
        end
      end
    end

    describe '.datetime_filter' do
      let!(:recurring) do
        create :calendar_event, start_datetime: start, end_datetime: start + 1.hour, frequency: 'DAILY'
      end
      let!(:expired) do
        create :calendar_event, start_datetime: start, end_datetime: start + 1.hour, frequency: 'CUSTOM',
                                interval: 1, interval_unit: 'DAILY', repeat_until: start + 2.days
      end
      let!(:single) { create :calendar_event, start_datetime: start, end_datetime: start + 1.hour }

      it 'returns recurring events that started before the window and have not ended' do
        result = CalendarEvent.datetime_filter(start + 10.days, start + 11.days)
        expect(result).to include(recurring)
        expect(result).not_to include(single, expired)
      end

      it 'returns one-time events inside the window' do
        expect(CalendarEvent.datetime_filter(start - 1.hour, start + 2.hours)).to include(single, recurring, expired)
      end
    end
  end
end
