# frozen_string_literal: true

require 'rails_helper'

describe CalendarEvents::SearchService do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create :user }
  let(:team) { create :team, created_by: user }
  let(:repository) { create :repository, team: team, created_by: user }
  let(:row) { create :repository_row, repository: repository, created_by: user, name: 'Centrifuge' }
  let(:now) { Time.utc(2030, 1, 1, 8, 0) }
  let(:start) { Time.utc(2030, 1, 7, 10, 0) }

  around { |example| travel_to(now) { example.run } }

  def event(subjects: [row], start_at: start, **attributes)
    create :calendar_event, team: team, created_by: user, subjects: subjects,
                            start_datetime: start_at, end_datetime: start_at + 1.hour, **attributes
  end

  def search(query: nil, cursor: nil, limit: 20)
    described_class.new(user: user, team: team, query: query, cursor: cursor, limit: limit)
  end

  def starts(events)
    events.map { |e| e.occurrence_start || e.event_start }
  end

  it 'returns upcoming events, soonest first' do
    later = event(start_at: start + 2.days)
    sooner = event

    expect(search.call).to eq [sooner, later]
  end

  it 'leaves out events that are over and keeps the one in progress' do
    event(start_at: now - 2.hours)
    ongoing = event(start_at: now - 30.minutes)

    expect(search.call).to eq [ongoing]
  end

  it 'leaves out cancelled events' do
    event(cancelled: true)

    expect(search.call).to be_empty
  end

  it 'leaves out events in inventories the user cannot read and on archived items' do
    other_user = create :user
    other_team = create :team, created_by: other_user
    other_repository = create :repository, team: other_team, created_by: other_user
    event(subjects: [create(:repository_row, repository: other_repository, created_by: other_user)])
    event(subjects: [create(:repository_row, repository: repository, created_by: user, archived: true,
                                             archived_by: user, archived_on: now)])

    expect(search.call).to be_empty
  end

  describe 'query' do
    let!(:by_name) { event(name: 'Weekly calibration') }
    let!(:by_description) { event(name: 'Booking', description: '<p>Bring the calibration kit</p>') }
    let!(:by_item) do
      event(name: 'Booking', subjects: [create(:repository_row, repository: repository, created_by: user,
                                                                name: 'Calibration scale')])
    end
    let!(:unrelated) { event(name: 'Usage') }

    it 'matches the title, the description and the item names' do
      expect(search(query: 'calibration').call).to contain_exactly(by_name, by_description, by_item)
    end

    it 'does not match html in the description' do
      expect(search(query: 'p>').call).to be_empty
    end

    it 'returns each event once when it has several matching items' do
      pipettes = ['Pipette A', 'Pipette B'].map do |name|
        create :repository_row, repository: repository, created_by: user, name: name
      end
      booking = event(name: 'Pipette', subjects: pipettes)

      expect(search(query: 'pipette').call).to eq [booking]
    end
  end

  it 'lists each occurrence of a series that never ends' do
    series = event(frequency: 'WEEKLY')

    results = search(limit: 3).call

    expect(results.map(&:id)).to all(eq series.id)
    expect(starts(results)).to eq [start, start + 1.week, start + 2.weeks]
  end

  it 'leaves out occurrences replaced by an exception' do
    series = event(frequency: 'DAILY', repeat_until: nil)
    create :calendar_event, team: team, created_by: user, subjects: [row], recurring_event: series,
                            original_start_at: start, start_datetime: start, end_datetime: start + 1.hour,
                            cancelled: true

    expect(starts(search(limit: 1).call)).to eq [start + 1.day]
  end

  it 'finds occurrences beyond the first window' do
    far = event(start_at: start + 6.months)

    expect(search.call).to eq [far]
  end

  it 'leaves out events beyond the horizon' do
    event(start_at: start + 2.years)

    expect(search.call).to be_empty
  end

  it 'stops at the horizon when a series never produces an occurrence' do
    series = event(frequency: 'CUSTOM', interval: 1, interval_unit: 'DAILY')
    series.update_column(:interval_unit, 'BOGUS')

    service = search
    expect(service.call).to be_empty
    expect(service.next_cursor).to be_nil
  end

  it 'lists a full-day event at the start of its day in the user time zone' do
    Time.use_zone('Europe/Ljubljana') do
      timed = event(start_at: Time.zone.local(2030, 1, 7, 0, 30))
      full_day = create :calendar_event, team: team, created_by: user, subjects: [row],
                                         start_date: Date.new(2030, 1, 7), end_date: Date.new(2030, 1, 7)

      first_page = search(limit: 1)
      expect(first_page.call).to eq [full_day]
      expect(search(cursor: first_page.next_cursor, limit: 1).call).to eq [timed]
    end
  end

  it 'lists a moved occurrence once, at its new time' do
    series = event(frequency: 'DAILY')
    moved = create :calendar_event, team: team, created_by: user, subjects: [row], recurring_event: series,
                                    original_start_at: start, start_datetime: start + 3.hours,
                                    end_datetime: start + 4.hours

    results = search(limit: 3).call

    expect(results.first).to eq moved
    expect(starts(results)).to eq [start + 3.hours, start + 1.day, start + 2.days]
  end

  it 'stops when no matching occurrence is left' do
    event(start_at: now - 10.days, frequency: 'CUSTOM', interval: 1, interval_unit: 'DAILY', repeat_count: 3)
    upcoming = event

    service = search
    expect(service.call).to eq [upcoming]
    expect(service.next_cursor).to be_nil
  end

  describe 'paging' do
    let!(:events) do
      # Two events share every start time, so the cursor must break ties by id
      Array.new(5) { |i| [event(start_at: start + i.days), event(start_at: start + i.days)] }.flatten
    end

    it 'pages through every event once, in order' do
      collected = []
      cursor = nil

      loop do
        service = search(cursor: cursor, limit: 3)
        collected.concat(service.call)
        cursor = service.next_cursor
        break unless cursor
      end

      expect(collected).to eq(events.sort_by { |e| [e.start_datetime, e.id] })
    end

    it 'has no cursor on the last page' do
      service = search(limit: 10)
      service.call

      expect(service.next_cursor).to be_nil
    end

    it 'starts from the beginning with an invalid cursor' do
      expect(search(cursor: 'invalid', limit: 1).call).to eq [events.first]
    end
  end
end
