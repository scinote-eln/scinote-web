# frozen_string_literal: true

class AddUniquenessScanTargetsToRepositories < ActiveRecord::Migration[7.2]
  def change
    change_table :repositories, bulk: true do |t|
      t.jsonb :uniqueness_scan_targets, default: {}, null: false
      t.datetime :uniqueness_scan_requested_at
      t.boolean :uniqueness_banner_dismissed, default: false, null: false
    end
  end
end
