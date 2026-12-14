# frozen_string_literal: true

require 'rails_helper'

describe RepositoryUniquenessConflictsScanJob do
  let(:user) { create :user }
  let(:repository) { create :repository, created_by: user }
  let(:column) { create :repository_column, :text_type, repository: repository, created_by: user }

  def create_row(name, **attrs)
    create :repository_row, repository: repository, name: name, created_by: user, last_modified_by: user, **attrs
  end

  let!(:first) { create_row('Sample') }
  let!(:second) { create_row('sample') }
  let!(:third) { create_row('Other') }
  let!(:unique) { create_row('Unique', uniqueness_conflict: true) }

  before do
    RepositoryCell.create_with_value!(first, column, 'Lot 42', user)
    RepositoryCell.create_with_value!(third, column, 'Lot 42', user)
    repository.update_columns(uniqueness_scan_targets: { 'name' => false, column.id.to_s => true })
  end

  it 'flags items with uniqueness conflicts and stores their count; items conflicting in several columns count once' do
    described_class.perform_now(repository.id)

    expect(repository.repository_rows.where(uniqueness_conflict: true)).to contain_exactly(first, second, third)
    expect(repository.reload.uniqueness_conflicts_count).to eq(3)
  end

  it 'broadcasts the new count to the inventory page' do
    expect { described_class.perform_now(repository.id) }
      .to have_broadcasted_to(repository).from_channel(RepositoryDuplicatesChannel).with(count: 3, dismissed: false)
  end

  it 'clears flags and count once duplicates are resolved, and removes the resolved columns from the report' do
    described_class.perform_now(repository.id)
    second.update_columns(name: 'Second')
    third.repository_cells.find_by(repository_column: column).value.update_columns(data: 'Lot 43')

    described_class.perform_now(repository.id)

    expect(repository.repository_rows.where(uniqueness_conflict: true)).to be_empty
    expect(repository.reload.uniqueness_conflicts_count).to eq(0)
    expect(repository.uniqueness_scan_targets).to eq({})
  end

  it 'keeps columns that still have duplicates in the report' do
    second.update_columns(name: 'Second')

    described_class.perform_now(repository.id)

    expect(repository.repository_rows.where(uniqueness_conflict: true)).to contain_exactly(first, third)
    expect(repository.reload.uniqueness_scan_targets).to eq(column.id.to_s => true)
  end

  it 'does not scan columns with enforced uniqueness that are not in the report' do
    repository.update_columns(uniqueness_scan_targets: {}, enforce_unique_item_names: true)

    described_class.perform_now(repository.id)

    expect(repository.repository_rows.where(uniqueness_conflict: true)).to be_empty
  end

  describe '.schedule' do
    around do |example|
      queue_adapter = ActiveJob::Base.queue_adapter
      ActiveJob::Base.queue_adapter = :test
      example.run
    ensure
      ActiveJob::Base.queue_adapter = queue_adapter
    end

    it 'enqueues a scan' do
      expect { described_class.schedule(repository.id) }.to have_enqueued_job(described_class).with(repository.id)
    end

    it 'does nothing when inventory integrity is disabled' do
      allow(RepositoryBase).to receive(:inventory_integrity_enabled?).and_return(false)

      expect { described_class.schedule(repository.id) }.not_to have_enqueued_job(described_class)
    end
  end

  describe '.run' do
    around do |example|
      queue_adapter = ActiveJob::Base.queue_adapter
      ActiveJob::Base.queue_adapter = :test
      example.run
    ensure
      ActiveJob::Base.queue_adapter = queue_adapter
    end

    it 'flags duplicates right away in a small inventory' do
      expect { described_class.run(repository.id) }.not_to have_enqueued_job(described_class)

      expect(repository.reload.uniqueness_conflicts_count).to eq(3)
    end

    it 'flags duplicates in the background in a large inventory and marks the scan as in progress until done' do
      stub_const("#{described_class}::FOREGROUND_ITEMS_LIMIT", 3)

      expect { described_class.run(repository.id) }.to have_enqueued_job(described_class).with(repository.id)
      expect(repository.duplicates_scan_status).to eq(in_progress: true, count: 0)

      described_class.perform_now(repository.id)

      expect(repository.duplicates_scan_status).to eq(in_progress: false, count: 3)
    end
  end
end
