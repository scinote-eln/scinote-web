# frozen_string_literal: true

require 'rails_helper'

describe RepositoryActions::RestoreRowsService do
  let(:user) { create :user }
  let(:team) { create :team, created_by: user }
  let(:repository) { create :repository, team: team, created_by: user }
  let(:row_1) { create :repository_row, :archived, repository: repository }
  let(:row_2) { create :repository_row, :archived, repository: repository }
  let(:row_3) { create :repository_row, :archived, repository: repository }
  let(:repository_rows_ids) { [row_1, row_2, row_3].map(&:id) }

  let(:service_call) do
    RepositoryActions::RestoreRowsService.call(repository: repository,
                                               user: user,
                                               repository_rows: repository_rows_ids,
                                               team: team)
  end

  context 'when have no rows' do
    let(:repository_rows_ids) { [] }

    it 'returns errors for no rows' do
      expect(service_call.errors).to have_key(:repository_rows)
    end
  end

  context 'when have rows' do
    it 'update rows restored_by, restored_on, archived' do
      expect { service_call }
        .to(change { row_1.reload.restored_by }
              .and(change { row_1.restored_on })
              .and(change { row_1.archived }))
    end

    it 'creates 3 activities' do
      expect { service_call }.to change { Activity.count }.by(3)
    end
  end

  context 'when have invalid item' do
    let(:invalid_row) do
      r = create :repository_row, :archived, repository: repository
      r.name = ''
      r.save(validate: false)
      r
    end

    let(:repository_rows_ids) { [row_1, row_2, row_3, invalid_row].map(&:id) }

    it 'rollback all archived items' do
      expect { service_call }.not_to(change { row_1.reload.restored_on })
    end

    it 'destory created activities' do
      expect { service_call }.to change { Activity.count }.by(0)
    end

    it 'returns error' do
      expect(service_call.errors).to have_key(:restoring_error)
    end
  end

  context 'when restoring would break uniqueness' do
    let(:repository_rows_ids) { [row_1.id] }

    context 'with a name already taken by an active item' do
      before do
        row_1.update_columns(name: 'Sample')
        create :repository_row, repository: repository, name: ' sample'
        repository.update_columns(enforce_unique_item_names: true)
      end

      it 'blocks the restore with a name error' do
        expect(service_call.errors[:uniqueness_error])
          .to eq(I18n.t('repositories.restore_records.name_not_unique'))
        expect(row_1.reload.archived).to be(true)
      end
    end

    context 'with values taken in unique text columns' do
      let(:column_a) { create :repository_column, :text_type, repository: repository, created_by: user, name: 'Lot' }
      let(:column_b) { create :repository_column, :text_type, repository: repository, created_by: user, name: 'Code' }
      let(:active_row) { create :repository_row, repository: repository }

      before do
        RepositoryCell.create_with_value!(active_row, column_a, 'L1', user)
        RepositoryCell.create_with_value!(active_row, column_b, 'C1', user)
        RepositoryCell.create_with_value!(row_1, column_a, 'L1', user)
        RepositoryCell.create_with_value!(row_1, column_b, 'C1', user)
        column_a.update!(enforce_unique: true)
        column_b.update!(enforce_unique: true)
      end

      it 'blocks the restore and lists the columns' do
        expect(service_call.errors[:uniqueness_error])
          .to eq(I18n.t('repositories.restore_records.columns_not_unique', columns: 'Lot, Code'))
        expect(row_1.reload.archived).to be(true)
      end
    end

    context 'with two selected items sharing a name' do
      let(:repository_rows_ids) { [row_1.id, row_2.id] }

      before do
        repository.update_columns(enforce_unique_item_names: true)
        row_1.update_columns(name: 'Twin')
        row_2.update_columns(name: 'Twin')
      end

      it 'restores none of them' do
        expect(service_call.errors).to have_key(:uniqueness_error)
        expect([row_1.reload.archived, row_2.reload.archived]).to all(be(true))
      end
    end
  end

  context 'when want to restore already restored row' do
    let(:archived_item) { create :repository_row, repository: repository }
    let(:repository_rows_ids) { [archived_item.id] }

    it 'returns errors for no rows because its ignored' do
      expect(service_call.errors).to have_key(:repository_rows)
    end
  end
end
