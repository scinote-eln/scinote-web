# frozen_string_literal: true

require 'rails_helper'

describe 'Inventory duplicates scan triggers' do
  around do |example|
    queue_adapter = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :test
    example.run
  ensure
    ActiveJob::Base.queue_adapter = queue_adapter
  end

  let(:user) { create :user }
  let(:repository) { create :repository, created_by: user }
  let(:column) { create :repository_column, :text_type, repository: repository, created_by: user }
  let!(:row) { create :repository_row, repository: repository, name: 'Sample', created_by: user, last_modified_by: user }

  it 'does not scan when uniqueness is turned on for a column outside the report' do
    expect { repository.update!(enforce_unique_item_names: true) }.not_to have_enqueued_job(RepositoryUniquenessConflictsScanJob)
    expect { column.update!(enforce_unique: true) }.not_to have_enqueued_job(RepositoryUniquenessConflictsScanJob)
  end

  it 'removes the Name column from the report and rescans once uniqueness is enforced on it' do
    repository.update_columns(uniqueness_scan_targets: { 'name' => false, column.id.to_s => true })

    expect { repository.update!(enforce_unique_item_names: true) }.to have_enqueued_job(RepositoryUniquenessConflictsScanJob)
    expect(repository.reload.uniqueness_scan_targets).to eq(column.id.to_s => true)
  end

  it 'removes a Text column from the report and rescans once uniqueness is enforced on it' do
    repository.update_columns(uniqueness_scan_targets: { column.id.to_s => false })

    expect { column.update!(enforce_unique: true) }.to have_enqueued_job(RepositoryUniquenessConflictsScanJob)
    expect(repository.reload.uniqueness_scan_targets).to eq({})
  end

  it 'removes the Name column from the report when the kept case sensitive setting is saved again' do
    repository.update_columns(enforce_unique_item_names: true, unique_item_names_case_sensitive: true,
                              uniqueness_scan_targets: { 'name' => false })

    expect { repository.update!(enforce_unique_item_names: true, unique_item_names_case_sensitive: true) }
      .to have_enqueued_job(RepositoryUniquenessConflictsScanJob)
    expect(repository.reload.uniqueness_scan_targets).to eq({})
  end

  it 'removes a Text column from the report when the kept case sensitive setting is saved again' do
    column.update!(enforce_unique: true, unique_case_sensitive: true)
    repository.update_columns(uniqueness_scan_targets: { column.id.to_s => false })

    expect { column.update!(enforce_unique: true, unique_case_sensitive: true) }
      .to have_enqueued_job(RepositoryUniquenessConflictsScanJob)
    expect(repository.reload.uniqueness_scan_targets).to eq({})
  end

  it 'removes a deleted Text column from the report and rescans' do
    repository.update_columns(uniqueness_scan_targets: { column.id.to_s => false })

    expect { column.destroy! }.to have_enqueued_job(RepositoryUniquenessConflictsScanJob)
    expect(repository.reload.uniqueness_scan_targets).to eq({})
  end

  it 'does not scan on unrelated column changes' do
    repository.update_columns(uniqueness_scan_targets: { column.id.to_s => false })

    expect { column.update!(name: 'Renamed') }.not_to have_enqueued_job(RepositoryUniquenessConflictsScanJob)
  end

  context 'when enforcing uniqueness is refused because of duplicates' do
    let!(:twin) { create :repository_row, repository: repository, name: 'sample', created_by: user, last_modified_by: user }

    it 'adds the Name column to the report with the requested case option and flags the duplicates' do
      repository.assign_attributes(enforce_unique_item_names: true, unique_item_names_case_sensitive: false)
      expect(repository.save).to be(false)

      repository.scan_for_duplicates!(Repository::UNIQUENESS_SCAN_NAME_TARGET, repository.unique_item_names_case_sensitive?)

      repository.reload
      expect(repository.enforce_unique_item_names).to be(false)
      expect(repository.uniqueness_scan_targets).to eq('name' => false)
      expect(repository.uniqueness_conflicts_count).to eq(2)
      expect(repository.repository_rows.where(uniqueness_conflict: true)).to contain_exactly(row, twin)
    end

    it 'shows the closed banner again' do
      repository.update_columns(uniqueness_banner_dismissed: true)

      repository.scan_for_duplicates!(Repository::UNIQUENESS_SCAN_NAME_TARGET, false)

      expect(repository.reload.uniqueness_banner_dismissed).to be(false)
    end

    it 'adds a Text column to the report from the column update' do
      RepositoryCell.create_with_value!(row, column, 'Lot 42', user)
      RepositoryCell.create_with_value!(twin, column, 'lot 42', user)

      service = RepositoryColumns::UpdateColumnService.call(
        user: user, team: repository.team, column: column,
        params: ActionController::Parameters.new(enforce_unique: true, unique_case_sensitive: false).permit!
      )

      expect(service.succeed?).to be(false)
      expect(column.reload.enforce_unique?).to be(false)
      expect(repository.reload.uniqueness_scan_targets).to eq(column.id.to_s => false)
      expect(repository.uniqueness_conflicts_count).to eq(2)
    end
  end

  it 'does not touch flags when an item that is not a duplicate is renamed' do
    expect { row.update!(name: 'Fixed') }.not_to(change { row.reload.uniqueness_conflict })
  end

  context 'when items are flagged with a uniqueness conflict' do
    let!(:twin) { create :repository_row, repository: repository, name: 'sample', created_by: user, last_modified_by: user }

    before do
      repository.update_columns(uniqueness_scan_targets: { 'name' => false })
      RepositoryRow.where(id: [row.id, twin.id]).update_all(uniqueness_conflict: true)
      repository.update_columns(uniqueness_conflicts_count: 2)
      row.reload
    end

    it 'broadcasts the lower count once an item is fixed' do
      expect { row.update!(name: 'Fixed') }
        .to have_broadcasted_to(repository).from_channel(RepositoryDuplicatesChannel).with(count: 0, dismissed: false)
    end

    it 'unflags the item and its former duplicate once it is renamed, without a rescan' do
      expect { row.update!(name: 'Fixed') }.not_to have_enqueued_job(RepositoryUniquenessConflictsScanJob)

      expect(repository.repository_rows.where(uniqueness_conflict: true)).to be_empty
      expect(repository.reload.uniqueness_conflicts_count).to eq(0)
    end

    it 'keeps the other items flagged while they still collide with each other' do
      third = build :repository_row, repository: repository, name: 'SAMPLE', created_by: user, last_modified_by: user,
                                     uniqueness_conflict: true
      third.save!(validate: false)

      row.update!(name: 'Fixed')

      expect(repository.repository_rows.where(uniqueness_conflict: true)).to contain_exactly(twin, third)
      expect(repository.reload.uniqueness_conflicts_count).to eq(2)
    end

    it 'keeps the flags while the items still collide in another column' do
      cell = RepositoryCell.create_with_value!(row, column, 'Lot 42', user)
      RepositoryCell.create_with_value!(twin, column, 'Lot 42', user)
      repository.update_columns(uniqueness_scan_targets: { 'name' => false, column.id.to_s => true })

      cell.value.update!(data: 'Lot 43')

      expect(repository.repository_rows.where(uniqueness_conflict: true)).to contain_exactly(row, twin)
    end

    it 'unflags both items once their unique text values no longer collide' do
      cell = RepositoryCell.create_with_value!(row, column, 'Lot 42', user)
      RepositoryCell.create_with_value!(twin, column, 'Lot 42', user)
      repository.update_columns(uniqueness_scan_targets: { column.id.to_s => true })

      cell.value.update!(data: 'Lot 43')

      expect(repository.repository_rows.where(uniqueness_conflict: true)).to be_empty
      expect(repository.reload.uniqueness_conflicts_count).to eq(0)
    end

    it 'unflags both items when the unique text value of one is deleted' do
      cell = RepositoryCell.create_with_value!(row, column, 'Lot 42', user)
      RepositoryCell.create_with_value!(twin, column, 'Lot 42', user)
      repository.update_columns(uniqueness_scan_targets: { column.id.to_s => true })

      cell.value.destroy!

      expect(repository.repository_rows.where(uniqueness_conflict: true)).to be_empty
      expect(repository.reload.uniqueness_conflicts_count).to eq(0)
    end

    it 'unflags both items when one is archived' do
      row.archive!(user)

      expect(repository.repository_rows.where(uniqueness_conflict: true)).to be_empty
      expect(repository.reload.uniqueness_conflicts_count).to eq(0)
    end

    it 'unflags the other item when one is deleted' do
      RepositoryCell.create_with_value!(row, column, 'Lot 42', user)

      row.destroy!

      expect(twin.reload.uniqueness_conflict).to be(false)
      expect(repository.reload.uniqueness_conflicts_count).to eq(0)
    end
  end
end
