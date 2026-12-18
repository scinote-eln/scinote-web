# frozen_string_literal: true

require 'rails_helper'

describe CalendarEvents::UpdateService do
  let(:user) { create :user }
  let(:team) { create :team, created_by: user }
  let(:repository) { create :repository, team: team, created_by: user }
  let(:row) { create :repository_row, repository: repository, created_by: user }
  let(:other_row) { create :repository_row, repository: repository, created_by: user }
  let(:participant) { create :user }
  let(:start) { Time.utc(2030, 1, 6, 10, 0) }
  let(:rule) { { frequency: 'WEEKLY' } }
  let!(:series) do
    create :calendar_event, team: team, created_by: user, subject: row, name: 'Weekly calibration',
                            start_datetime: start, end_datetime: start + 1.hour, users: [participant], **rule
  end
  let(:third) { start + 2.weeks }
  let(:subjects) { [row] }
  let(:params) do
    { name: 'Changed', start_datetime: (third + 2.hours).iso8601, end_datetime: (third + 4.hours).iso8601,
      start_date: nil, end_date: nil }
  end

  def call(scope, event: series, occurrence_start_at: third.iso8601, params: self.params)
    described_class.call(event: event, params: ActionController::Parameters.new(params).permit!, subjects: subjects,
                         scope: scope, occurrence_start_at: occurrence_start_at)
  end

  def window
    [start, start + 10.weeks]
  end

  describe 'this event' do
    it 'creates an override linked to the series and excludes the occurrence from the series' do
      override = call('this')

      expect(override).to be_persisted
      expect(override.recurring_event).to eq series
      expect(override.original_start_at).to eq third
      expect(override.name).to eq 'Changed'
      expect(override.start_datetime).to eq third + 2.hours
      expect(override.end_datetime).to eq third + 4.hours
      expect(override).not_to be_recurring
      expect(override.users).to contain_exactly(participant)
      expect(series.reload.name).to eq 'Weekly calibration'
      expect(series.occurrences_between(*window)).not_to include(third)
      expect(series.occurrences_between(*window).size).to eq 10
    end

    it 'allows different items on the override' do
      override = described_class.call(event: series, params: ActionController::Parameters.new(params).permit!,
                                      subjects: [other_row], scope: 'this', occurrence_start_at: third.iso8601)

      expect(override.subjects).to contain_exactly(other_row)
      expect(series.reload.subjects).to contain_exactly(row)
    end

    it 'never makes the override recurring' do
      override = call('this', params: params.merge(frequency: 'DAILY'))

      expect(override.frequency).to eq 'ONCE'
      expect(series.reload.frequency).to eq 'WEEKLY'
    end

    it 'updates an existing override instead of creating a new one' do
      override = call('this')

      expect do
        call('this', event: override, occurrence_start_at: nil, params: params.merge(name: 'Again'))
      end.not_to change(CalendarEvent, :count)
      expect(override.reload.name).to eq 'Again'
      expect(override.original_start_at).to eq third
    end

    it 'rejects a time that is not an occurrence of the series' do
      expect { call('this', occurrence_start_at: (third + 1.day).iso8601) }
        .to raise_error(ArgumentError)
    end

    it 'rejects an unknown scope' do
      expect { call('some') }.to raise_error(ArgumentError)
    end
  end

  describe 'this and following events' do
    it 'ends the series before the occurrence and starts a new series' do
      new_series = call('following')

      expect(new_series).not_to eq series
      expect(new_series).to be_recurring
      expect(new_series.name).to eq 'Changed'
      expect(new_series.start_datetime).to eq third + 2.hours
      expect(new_series.users).to contain_exactly(participant)
      expect(new_series.subjects).to contain_exactly(row)
      expect(series.reload.name).to eq 'Weekly calibration'
      expect(series.occurrences_between(*window)).to eq [start, start + 1.week]
      expect(new_series.occurrences_between(*window).first).to eq third + 2.hours
    end

    it 'drops exceptions from the occurrence on' do
      call('this', occurrence_start_at: (start + 1.week).iso8601,
                   params: params.merge(start_datetime: (start + 1.week).iso8601,
                                        end_datetime: (start + 1.week + 1.hour).iso8601))
      call('this', occurrence_start_at: (start + 3.weeks).iso8601,
                   params: params.merge(start_datetime: (start + 3.weeks).iso8601,
                                        end_datetime: (start + 3.weeks + 1.hour).iso8601))

      call('following')

      expect(series.exceptions.reload.map(&:original_start_at)).to eq [start + 1.week]
    end

    it 'updates the whole series in place when editing the first occurrence' do
      result = call('following', occurrence_start_at: start.iso8601,
                                 params: params.merge(start_datetime: start.iso8601, end_datetime: (start + 1.hour).iso8601))

      expect(result).to eq series
      expect(series.reload.name).to eq 'Changed'
      expect(CalendarEvent.count).to eq 1
    end

    it 'gives the ended series a custom rule with an end date' do
      new_series = call('following')

      series.reload
      expect(series).to have_attributes(frequency: 'CUSTOM', interval: 1, interval_unit: 'WEEKLY')
      expect(series.repeat_until.to_date).to eq (start + 1.week).to_date
      expect(new_series.frequency).to eq 'WEEKLY'
    end

    it 'does not bring back occurrences when the ended series is edited again' do
      new_series = call('following')
      series.reload

      # Payload as sent by the edit form for the ended series
      call('all', occurrence_start_at: start.iso8601,
                  params: { name: 'Edited again', start_datetime: start.iso8601, end_datetime: (start + 1.hour).iso8601,
                            start_date: nil, end_date: nil, frequency: 'CUSTOM', interval: 1, interval_unit: 'WEEKLY',
                            repeat_count: nil, repeat_until: series.repeat_until.to_date.iso8601 })

      expect(series.reload.occurrences_between(*window)).to eq [start, start + 1.week]
      expect(new_series.reload.occurrences_between(*window).first).to eq third + 2.hours
    end

    context 'with a series limited by count' do
      let(:rule) { { frequency: 'CUSTOM', interval: 1, interval_unit: 'WEEKLY', repeat_count: 5 } }

      it 'keeps the total number of occurrences' do
        new_series = call('following', params: params.merge(frequency: 'CUSTOM', interval: 1,
                                                            interval_unit: 'WEEKLY', repeat_count: 5))

        series.reload
        expect(series.repeat_count).to be_nil
        expect(series.occurrences_between(*window).size).to eq 2
        expect(new_series.repeat_count).to eq 3
        expect(new_series.occurrences_between(*window).size).to eq 3
      end
    end
  end

  describe 'all events' do
    it 'shifts every occurrence, including past ones, by the change of the edited occurrence' do
      result = call('all')

      expect(result).to eq series
      series.reload
      expect(series.name).to eq 'Changed'
      expect(series.start_datetime).to eq start + 2.hours
      expect(series.end_datetime).to eq start + 4.hours
    end

    it 'keeps existing overrides unchanged and aligned with shifted occurrences' do
      override = call('this', occurrence_start_at: (start + 1.week).iso8601,
                              params: params.merge(name: 'Override', start_datetime: (start + 1.week).iso8601,
                                                   end_datetime: (start + 1.week + 1.hour).iso8601))

      call('all')

      override.reload
      expect(override.name).to eq 'Override'
      expect(override.start_datetime).to eq start + 1.week
      expect(override.original_start_at).to eq start + 1.week + 2.hours
      expect(series.reload.occurrences_between(*window)).not_to include(start + 1.week + 2.hours)
    end

    it 'restores deleted occurrences with the updated values and keeps overrides' do
      override = call('this', occurrence_start_at: (start + 1.week).iso8601, params: params.merge(name: 'Override'))
      series.exception_at(third).update!(cancelled: true)

      call('all', occurrence_start_at: start.iso8601,
                  params: params.merge(start_datetime: (start + 2.hours).iso8601, end_datetime: (start + 3.hours).iso8601))

      series.reload
      expect(series.exceptions).to contain_exactly(override)
      expect(series.occurrences_between(*window)).to include(third + 2.hours)
      expect(series.occurrences_between(*window)).not_to include(start + 1.week + 2.hours)
    end

    it 'applies a new rule to the series' do
      call('all', params: params.merge(frequency: 'DAILY'))

      expect(series.reload.frequency).to eq 'DAILY'
    end

    it 'drops overrides when the rule changes' do
      call('this', occurrence_start_at: (start + 1.week).iso8601, params: params.merge(name: 'Override'))
      series.exception_at(third).update!(cancelled: true)

      call('all', params: params.merge(frequency: 'DAILY'))

      expect(series.reload.exceptions).to be_empty
      expect(series.occurrences_between(*window)).to include(third + 2.hours)
    end

    it 'keeps overrides when an ended series is saved with its end date as the form sends it' do
      call('following')
      override = call('this', occurrence_start_at: (start + 1.week).iso8601, params: params.merge(name: 'Override'))
      series.reload

      call('all', occurrence_start_at: start.iso8601,
                  params: { name: 'Edited', start_datetime: start.iso8601, end_datetime: (start + 1.hour).iso8601,
                            start_date: nil, end_date: nil, frequency: 'CUSTOM', interval: 1, interval_unit: 'WEEKLY',
                            repeat_count: nil, repeat_until: series.repeat_until.to_date.iso8601 })

      expect(series.reload.exceptions).to contain_exactly(override)
    end
  end

  context 'when editing an override' do
    let!(:override) do
      call('this', params: params.merge(name: 'Override'))
    end
    let(:override_form) do
      { name: 'From override', start_datetime: override.start_datetime.iso8601,
        end_datetime: override.end_datetime.iso8601, start_date: nil, end_date: nil, frequency: 'ONCE' }
    end

    it 'keeps the series rule and dates when all events are saved from an unchanged override form' do
      call('all', event: override, occurrence_start_at: nil, params: override_form)

      series.reload
      expect(series.frequency).to eq 'WEEKLY'
      expect(series.name).to eq 'From override'
      expect(series.start_datetime).to eq start
      expect(CalendarEvent.exists?(override.id)).to be false
      expect(series.occurrences_between(*window)).to include(third)
    end

    it 'shifts the series only by the change made in the override form' do
      call('all', event: override, occurrence_start_at: nil,
                  params: override_form.merge(start_datetime: (override.start_datetime + 1.hour).iso8601,
                                              end_datetime: (override.end_datetime + 1.hour).iso8601))

      expect(series.reload.start_datetime).to eq start + 1.hour
    end

    it 'deletes the override and applies changed items to the series' do
      described_class.call(event: override, params: ActionController::Parameters.new(override_form).permit!,
                           subjects: [other_row], scope: 'all', occurrence_start_at: nil)

      expect(CalendarEvent.exists?(override.id)).to be false
      expect(series.reload.subjects).to contain_exactly(other_row)
    end

    context 'when the override replaces the first occurrence' do
      let!(:override) do
        call('this', occurrence_start_at: start.iso8601,
                     params: params.merge(name: 'Override', start_datetime: (start + 1.hour).iso8601,
                                          end_datetime: (start + 2.hours).iso8601))
      end

      it 'applies following to the whole series and keeps the rule' do
        result = call('following', event: override, occurrence_start_at: nil, params: override_form)

        expect(result).to eq series
        series.reload
        expect(series.frequency).to eq 'WEEKLY'
        expect(series.name).to eq 'From override'
        expect(series.start_datetime).to eq start
        expect(CalendarEvent.exists?(override.id)).to be false
      end
    end

    it 'starts the following series on the original slot and keeps the rule' do
      new_series = call('following', event: override, occurrence_start_at: nil, params: override_form)

      expect(new_series.frequency).to eq 'WEEKLY'
      expect(new_series.start_datetime).to eq third
      expect(CalendarEvent.exists?(override.id)).to be false
    end
  end

  context 'with subjects from different repositories' do
    let(:foreign_row) do
      create :repository_row, repository: create(:repository, team: team, created_by: user), created_by: user
    end
    let(:subjects) { [row, foreign_row] }

    it 'rejects the update and keeps the event unchanged' do
      expect { call(nil) }.to raise_error(ActiveRecord::RecordInvalid)
      expect(series.reload.name).to eq 'Weekly calibration'
      expect(series.subjects).to contain_exactly(row)
    end
  end

  context 'with a full day series' do
    let!(:series) do
      create :calendar_event, team: team, created_by: user, subject: row, frequency: 'DAILY',
                              start_datetime: nil, end_datetime: nil,
                              start_date: Date.new(2030, 1, 6), end_date: Date.new(2030, 1, 6)
    end
    let(:params) do
      { name: 'Day off', start_date: '2030-01-09', end_date: '2030-01-09', start_datetime: nil, end_datetime: nil }
    end

    it 'creates an override for one day' do
      override = call('this', occurrence_start_at: '2030-01-08')

      expect(override.start_date).to eq Date.new(2030, 1, 9)
      expect(series.occurrences_between(Date.new(2030, 1, 6), Date.new(2030, 1, 10)))
        .to eq [Date.new(2030, 1, 6), Date.new(2030, 1, 7), Date.new(2030, 1, 9), Date.new(2030, 1, 10)]
    end

    it 'shifts the series by whole days' do
      call('all', occurrence_start_at: '2030-01-08')

      expect(series.reload.start_date).to eq Date.new(2030, 1, 7)
    end

    it 'splits the series at a day' do
      new_series = call('following', occurrence_start_at: '2030-01-08')

      expect(series.reload.occurrences_between(Date.new(2030, 1, 6), Date.new(2030, 1, 10)))
        .to eq [Date.new(2030, 1, 6), Date.new(2030, 1, 7)]
      expect(new_series.start_date).to eq Date.new(2030, 1, 9)
      expect(new_series.frequency).to eq 'DAILY'
    end
  end

  describe '#preview' do
    def preview(scope, event: series, occurrence_start_at: third.iso8601, params: self.params)
      described_class.new(event: event, params: ActionController::Parameters.new(params).permit!,
                          subjects: subjects, scope: scope, occurrence_start_at: occurrence_start_at).preview
    end

    def ranges(record)
      record.occurrence_ranges_between(*window)
    end

    # The preview must describe exactly the occurrences the real update saves
    def expect_preview_to_match(scope, **args)
      previewed = nil
      expect { previewed = preview(scope, **args) }.not_to change(CalendarEvent, :count)
      expect(previewed).to be_new_record
      expect(previewed).to be_valid

      expect(ranges(previewed)).to eq ranges(call(scope, **args).reload)
    end

    it 'does not write anything' do
      before = CalendarEvent.order(:id).map(&:attributes)

      %w(this following all).each { |scope| preview(scope) }

      expect(CalendarEvent.order(:id).map(&:attributes)).to eq before
    end

    it('matches scope this') { expect_preview_to_match('this') }
    it('matches scope following') { expect_preview_to_match('following') }
    it('matches scope all') { expect_preview_to_match('all') }

    it 'matches scope following from the first occurrence' do
      expect_preview_to_match('following', occurrence_start_at: start.iso8601,
                                           params: params.merge(start_datetime: (start + 2.hours).iso8601,
                                                                end_datetime: (start + 3.hours).iso8601))
    end

    it 'matches scope this when editing an override' do
      override = call('this')

      expect_preview_to_match('this', event: override, occurrence_start_at: nil,
                                      params: params.merge(start_datetime: (third + 5.hours).iso8601,
                                                           end_datetime: (third + 6.hours).iso8601))
    end

    context 'with an existing override elsewhere in the series' do
      before do
        call('this', occurrence_start_at: (start + 4.weeks).iso8601,
                     params: params.merge(start_datetime: (start + 4.weeks + 5.hours).iso8601,
                                          end_datetime: (start + 4.weeks + 6.hours).iso8601))
      end

      it('keeps the moved occurrence skipped with scope all') { expect_preview_to_match('all') }

      it 'brings the occurrence back when the rule changes' do
        expect_preview_to_match('all', params: params.merge(frequency: 'DAILY'))
      end
    end

    it 'raises for an invalid occurrence' do
      expect { preview('this', occurrence_start_at: (third + 1.minute).iso8601) }.to raise_error(ArgumentError)
    end
  end
end
