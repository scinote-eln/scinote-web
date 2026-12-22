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
  end

  describe 'Relations' do
    it { should belong_to(:created_by).class_name('User') }
    it { should belong_to(:team).class_name('Team') }
    it { should have_many :calendar_event_subjects }
    it { should have_many :calendar_event_participants }
    it { should have_many :users }
  end

  describe 'inventory items and connected destroys' do
    let(:user) { create(:user) }
    let(:team) { create(:team) }
    let(:repository) { create(:repository, team: team, created_by: user) }
    let(:repository_row) { create(:repository_row, repository: repository, created_by: user) }
    let(:other_row) { create(:repository_row, repository: repository, created_by: user) }

    def create_event(*rows)
      create(:calendar_event, team: team, created_by: user, subjects: rows)
    end

    it 'can have multiple items' do
      event = create_event(repository_row, other_row)

      expect(event.subjects).to contain_exactly(repository_row, other_row)
      expect(repository_row.calendar_events).to include(event)
      expect(other_row.calendar_events).to include(event)
    end

    it 'is invalid without items' do
      event = build(:calendar_event, team: team, created_by: user)
      event.calendar_event_subjects.clear

      expect(event).not_to be_valid
    end

    it 'is invalid with items from different inventories' do
      foreign_row = create(:repository_row)
      event = build(:calendar_event, team: team, created_by: user, subjects: [repository_row, foreign_row])

      expect(event).not_to be_valid
    end

    it 'destroys associated team' do
      create_event(repository_row)
      expect { team.destroy }.to change(CalendarEvent, :count).by(-1)
    end

    it 'destroys the event when its only item is destroyed' do
      create_event(repository_row)
      expect { repository_row.destroy }.to change(CalendarEvent, :count).by(-1)
    end

    it 'keeps the event for remaining items when one item is destroyed' do
      event = create_event(repository_row, other_row)

      expect { repository_row.destroy }.not_to change(CalendarEvent, :count)
      expect(event.reload.subjects).to contain_exactly(other_row)
    end

    it 'unassigns an archived item from events that have other items' do
      event = create_event(repository_row, other_row)

      repository_row.archive!(user)

      expect(event.reload.subjects).to contain_exactly(other_row)
      expect(CalendarEvent.repository_filter(repository.id).to_a).to eq [event]
    end

    it 'keeps the last item assigned when it is archived and hides the event' do
      event = create_event(repository_row)

      repository_row.archive!(user)

      expect(event.reload.subjects).to contain_exactly(repository_row)
      expect(CalendarEvent.with_active_repository_rows).not_to include(event)

      repository_row.restore!(user)
      expect(CalendarEvent.with_active_repository_rows).to include(event)
    end

    it 'does not unassign items when the whole inventory is archived' do
      event = create_event(repository_row, other_row)

      repository.archive!(user)

      expect(event.reload.subjects).to contain_exactly(repository_row, other_row)
      expect(CalendarEvent.with_active_repository_rows).not_to include(event)
    end

    it 'filters by any of its items' do
      event = create_event(repository_row, other_row)

      expect(CalendarEvent.repository_rows_filter([other_row.id])).to include(event)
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

    describe 'exceptions' do
      let(:frequency) { 'WEEKLY' }
      let(:interval) { nil }
      let(:interval_unit) { nil }
      let(:saved_event) { event.tap(&:save!) }

      def exception_for(occurrence, **attributes)
        create :calendar_event, team: saved_event.team, created_by: saved_event.created_by,
                                recurring_event: saved_event, original_start_at: occurrence,
                                start_datetime: occurrence, end_datetime: occurrence + 1.hour, **attributes
      end

      it 'skips overridden and cancelled occurrences' do
        exception_for(start + 1.week)
        exception_for(start + 2.weeks, cancelled: true)

        expect(saved_event.occurrences_between(start, start + 3.weeks)).to eq [start, start + 3.weeks]
        expect(saved_event.occurrences_between(start, start + 3.weeks, include_excluded: true).size).to eq 4
      end

      it 'does not allow a recurring exception' do
        exception = build :calendar_event, recurring_event: saved_event, original_start_at: start, frequency: 'DAILY'

        expect(exception).not_to be_valid
        expect(exception.errors[:frequency]).to be_present
      end

      it 'requires the original start of an exception' do
        exception = build :calendar_event, recurring_event: saved_event

        expect(exception).not_to be_valid
      end

      it 'destroys exceptions with the series' do
        exception_for(start + 1.week)

        expect { saved_event.destroy! }.to change(CalendarEvent, :count).by(-2)
      end

      it 'builds an exception placed on the occurrence with the series values' do
        exception = saved_event.exception_at(start + 1.week)

        expect(exception).to have_attributes(original_start_at: start + 1.week, start_datetime: start + 1.week,
                                             end_datetime: start + 1.week + 1.hour, frequency: 'ONCE',
                                             name: saved_event.name)
        expect(exception.subjects).to match_array(saved_event.subjects)
        expect(exception).to be_valid
      end

      it 'copies every column of the series to an exception except per-record ones, the rule and the dates' do
        saved_event.update!(description: 'Calibrate first', event_sub_type: 'maintenance', metadata: { 'a' => 1 })
        exception = saved_event.exception_at(start + 1.week)
        ignored = CalendarEvent::UNCOPIED_ATTRIBUTES + CalendarEvent::RULE_ATTRIBUTES + CalendarEvent::DATE_ATTRIBUTES

        expect(exception.attributes.except(*ignored)).to eq saved_event.attributes.except(*ignored)
      end

      it 'returns the stored exception or builds a new one' do
        exception = exception_for(start + 1.week)

        expect(saved_event.exception_at(start + 1.week)).to eq exception
        expect(saved_event.exception_at(start + 2.weeks)).to be_new_record
      end

      it 'locates the occurrence of the series' do
        expect(saved_event.locate_occurrence!((start + 1.week).iso8601)).to eq [saved_event, start + 1.week]
      end

      it 'locates the occurrence an exception replaced' do
        exception = exception_for(start + 1.week, start_datetime: start + 1.week + 2.hours,
                                                  end_datetime: start + 1.week + 3.hours)

        expect(exception.locate_occurrence!(nil)).to eq [saved_event, start + 1.week]
      end

      it 'rejects a time that is not an occurrence' do
        expect { saved_event.locate_occurrence!((start + 1.week + 1.minute).iso8601) }
          .to raise_error(ArgumentError, 'Invalid occurrence')
        expect { saved_event.locate_occurrence!('not a time') }.to raise_error(ArgumentError, 'Invalid occurrence')
      end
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

    describe '#occurrence_ranges_between' do
      let(:frequency) { 'DAILY' }

      it 'returns start and end times of occurrences intersecting the window' do
        result = event.occurrence_ranges_between(start + 30.minutes, start + 1.day + 30.minutes)

        expect(result).to eq [[start, start + 1.hour], [start + 1.day, start + 1.day + 1.hour]]
      end

      it 'drops an occurrence that ends exactly at the window start' do
        expect(event.occurrence_ranges_between(start + 1.hour, start + 2.hours)).to be_empty
      end

      context 'with a full-day event' do
        let(:event) do
          build :calendar_event, start_datetime: nil, end_datetime: nil, start_date: Date.new(2030, 1, 31),
                                 end_date: Date.new(2030, 2, 1)
        end

        it 'spans whole days in the current time zone' do
          Time.use_zone('Europe/Ljubljana') do
            expect(event.occurrence_ranges_between(Time.zone.local(2030, 1, 1), Time.zone.local(2030, 3, 1)))
              .to eq [[Time.zone.local(2030, 1, 31), Time.zone.local(2030, 2, 2)]]
          end
        end
      end
    end

    describe '#occurrences_overlapping' do
      let(:frequency) { 'DAILY' }

      it 'returns each occurrence with its range and drops the one already over' do
        result = event.occurrences_overlapping(start + 1.hour, start + 1.day + 30.minutes)

        expect(result).to eq [[start + 1.day, start + 1.day, start + 1.day + 1.hour]]
      end

      context 'with a full-day event' do
        let(:event) do
          build :calendar_event, start_datetime: nil, end_datetime: nil, start_date: Date.new(2030, 1, 31),
                                 end_date: Date.new(2030, 1, 31)
        end

        it 'returns the occurrence as a date' do
          Time.use_zone('Europe/Ljubljana') do
            expect(event.occurrences_overlapping(Time.zone.local(2030, 1, 1), Time.zone.local(2030, 3, 1)))
              .to eq [[Date.new(2030, 1, 31), Time.zone.local(2030, 1, 31), Time.zone.local(2030, 2, 1)]]
          end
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
