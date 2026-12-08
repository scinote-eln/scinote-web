# frozen_string_literal: true

class AddDescriptionToCalendarEvents < ActiveRecord::Migration[8.1]
  def change
    add_column :calendar_events, :description, :text
    add_column :calendar_events, :last_reminded_occurrence_at, :datetime
  end
end
