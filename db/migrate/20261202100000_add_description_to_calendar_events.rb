# frozen_string_literal: true

class AddDescriptionToCalendarEvents < ActiveRecord::Migration[8.1]
  def change
    add_column :calendar_events, :description, :text
  end
end
