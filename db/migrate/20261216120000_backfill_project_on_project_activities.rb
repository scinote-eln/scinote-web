# frozen_string_literal: true

class BackfillProjectOnProjectActivities < ActiveRecord::Migration[7.2]
  def up
    execute <<~SQL.squish
      UPDATE activities
      SET project_id = projects.id
      FROM projects
      WHERE activities.subject_type = 'Project'
        AND activities.subject_id = projects.id
        AND activities.project_id IS NULL
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
