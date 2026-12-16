# frozen_string_literal: true

class BackfillProjectOnMyModuleActivities < ActiveRecord::Migration[7.2]
  def up
    execute <<~SQL.squish
      UPDATE activities
      SET project_id = experiments.project_id
      FROM my_modules
      INNER JOIN experiments ON experiments.id = my_modules.experiment_id
      WHERE activities.subject_type = 'MyModule'
        AND activities.subject_id = my_modules.id
        AND activities.project_id IS NULL
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
