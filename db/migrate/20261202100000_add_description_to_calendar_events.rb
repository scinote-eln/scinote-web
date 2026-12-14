# frozen_string_literal: true

class AddDescriptionToCalendarEvents < ActiveRecord::Migration[8.1]
  def change
    add_column :calendar_events, :description, :text
    add_column :calendar_events, :last_reminded_occurrence_at, :datetime
    add_reference :calendar_events, :recurring_event, foreign_key: { to_table: :calendar_events }, index: false
    add_column :calendar_events, :original_start_at, :datetime
    add_column :calendar_events, :cancelled, :boolean, default: false, null: false

    add_index :calendar_events, %i(recurring_event_id original_start_at), unique: true,
                                name: 'index_calendar_events_on_recurring_event_and_original_start'
  end
end
