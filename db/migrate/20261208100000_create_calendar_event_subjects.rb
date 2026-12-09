# frozen_string_literal: true

class CreateCalendarEventSubjects < ActiveRecord::Migration[8.1]
  def up
    create_table :calendar_event_subjects do |t|
      t.references :calendar_event, null: false, foreign_key: true, index: false
      t.references :subject, polymorphic: true, null: false

      t.timestamps
    end

    add_index :calendar_event_subjects, %i(calendar_event_id subject_type subject_id),
              unique: true, name: 'index_calendar_event_subjects_on_event_and_subject'

    execute <<~SQL.squish
      INSERT INTO calendar_event_subjects (calendar_event_id, subject_type, subject_id, created_at, updated_at)
      SELECT id, subject_type, subject_id, created_at, updated_at FROM calendar_events
    SQL

    remove_reference :calendar_events, :subject, polymorphic: true, index: true
  end

  def down
    add_reference :calendar_events, :subject, polymorphic: true, index: true

    execute <<~SQL.squish
      UPDATE calendar_events
      SET subject_type = first_subjects.subject_type, subject_id = first_subjects.subject_id
      FROM (
        SELECT DISTINCT ON (calendar_event_id) calendar_event_id, subject_type, subject_id
        FROM calendar_event_subjects
        ORDER BY calendar_event_id, id
      ) first_subjects
      WHERE calendar_events.id = first_subjects.calendar_event_id
    SQL

    execute 'DELETE FROM calendar_event_participants WHERE calendar_event_id IN (SELECT id FROM calendar_events WHERE subject_id IS NULL)'
    execute 'DELETE FROM calendar_events WHERE subject_id IS NULL'

    change_column_null :calendar_events, :subject_type, false
    change_column_null :calendar_events, :subject_id, false

    drop_table :calendar_event_subjects
  end
end
