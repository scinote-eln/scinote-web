# frozen_string_literal: true

class AddUniqueNameIndexesToRepositories < ActiveRecord::Migration[7.2]
  disable_ddl_transaction!

  def change
    add_column :repository_rows, :enforce_unique_name, :boolean, default: false, null: false, if_not_exists: true
    add_column :repository_rows, :unique_name_case_sensitive, :boolean, default: false, null: false, if_not_exists: true
    
    # Set to the column id only while the column enforces unique values and the row is active
    add_column :repository_text_values, :unique_column_id, :bigint, if_not_exists: true
    add_column :repository_text_values, :unique_case_sensitive, :boolean, default: false, null: false, if_not_exists: true

    add_index :repository_rows,
              'repository_id, (CASE WHEN unique_name_case_sensitive THEN name ELSE LOWER(name) END)',
              unique: true,
              where: 'enforce_unique_name AND NOT archived',
              name: 'index_repository_rows_on_unique_name',
              algorithm: :concurrently,
              if_not_exists: true

    # Values can be up to 10000 characters, which exceeds the btree entry size limit, so the key is hashed
    add_index :repository_text_values,
              'unique_column_id, MD5(CASE WHEN unique_case_sensitive THEN data ELSE LOWER(data) END)',
              unique: true,
              where: 'unique_column_id IS NOT NULL',
              name: 'index_repository_text_values_on_unique_data',
              algorithm: :concurrently,
              if_not_exists: true
  end
end
