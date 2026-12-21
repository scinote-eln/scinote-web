# frozen_string_literal: true

class AddUniquenessConflictFlagsToRepositories < ActiveRecord::Migration[7.2]
  def change
    add_column :repositories, :uniqueness_conflicts_count, :integer, default: 0, null: false
    add_column :repository_rows, :uniqueness_conflict, :boolean, default: false, null: false
    add_index :repository_rows, :repository_id, where: 'uniqueness_conflict',
                                                name: 'index_repository_rows_on_repository_id_uniqueness_conflict'
  end
end
