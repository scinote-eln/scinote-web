# frozen_string_literal: true

require 'rails_helper'

describe RepositoryRows::DuplicateRepositoryRowService do
  let(:user) { create :user }
  let(:team) { create :team, created_by: user }
  let(:repository) { create :repository, team: team, created_by: user }
  let!(:column) { create :repository_column, :text_type, repository: repository }
  let!(:date_column) { create :repository_column, :date_type, repository: repository }
  let(:source_row) { create :repository_row, name: 'Original', repository: repository, created_by: user }
  let!(:source_text) { RepositoryCell.create_with_value!(source_row, column, 'original text', user) }
  let!(:source_date) { RepositoryCell.create_with_value!(source_row, date_column, '2026-11-11', user) }
  let(:params) { { repository_row: { name: 'Original (1)' } } }
  let(:service_call) do
    described_class.call(repository: repository, source_row: source_row, user: user, params: params)
  end
  let(:new_values) do
    service_call.repository_row.repository_cells.index_by(&:repository_column_id).transform_values(&:value)
  end

  context 'when no values were changed' do
    it 'copies the values of the original item' do
      expect(service_call.succeed?).to be true
      expect(service_call.repository_row.name).to eq('Original (1)')
      expect(new_values[column.id].data).to eq('original text')
      expect(new_values[date_column.id].data.to_date).to eq(Date.new(2026, 11, 11))
    end

    it 'keeps the original item values' do
      service_call

      expect(source_row.reload.repository_cells.count).to eq(2)
    end
  end

  context 'when the original item has a stock value' do
    let!(:stock_cell) { create :repository_cell, :stock_value, repository_row: source_row }

    it 'does not copy the stock value' do
      expect(service_call.succeed?).to be true
      expect(new_values.keys).to contain_exactly(column.id, date_column.id)
    end
  end

  context 'when values were changed or cleared' do
    let(:params) do
      { repository_row: { name: 'Original (1)' },
        repository_cells: { column.id.to_s => 'changed text', date_column.id.to_s => nil } }
    end

    it 'uses the changed values and does not copy the cleared ones' do
      expect(service_call.succeed?).to be true
      expect(new_values[column.id].data).to eq('changed text')
      expect(new_values).not_to have_key(date_column.id)
    end
  end

  context 'when a mandatory value is only on the original item' do
    before { column.update!(mandatory: true) }

    it 'counts the copied value' do
      expect(service_call.succeed?).to be true
    end

    context 'when it was cleared' do
      let(:params) { { repository_row: { name: 'Original (1)' }, repository_cells: { column.id.to_s => nil } } }

      it 'returns the mandatory cell error and creates nothing' do
        expect { service_call }.not_to(change(RepositoryRow, :count))
        expect(service_call.errors[:repository_cells])
          .to eq(column.id => [I18n.t('repositories.mandatory_column.missing_value', column: column.name)])
      end
    end
  end

  context 'when a copied value must be unique' do
    before { column.update!(enforce_unique: true) }

    it 'returns the unique cell error and creates nothing' do
      expect { service_call }.not_to(change(RepositoryRow, :count))
      expect(service_call.errors[:unique_cells]).to eq(column.id => ['An item with this value already exists'])
    end
  end

  context 'when a concurrent request saved the same copied unique value first' do
    before do
      column.update!(enforce_unique: true)
      allow_any_instance_of(RepositoryTextValue).to receive(:data_unique_in_column)
    end

    it 'returns the unique cell error and creates nothing' do
      expect { service_call }.not_to(change(RepositoryRow, :count))
      expect(service_call.errors[:unique_cells]).to eq(column.id => ['An item with this value already exists'])
    end
  end

  context 'when the original item has files' do
    let!(:asset_cell) { create :repository_cell, :asset_value, repository_row: source_row }
    let!(:second_asset_cell) { create :repository_cell, :asset_value, repository_row: source_row }
    let(:uploaded_keys) { [] }

    before do
      [asset_cell, second_asset_cell].each do |cell|
        cell.value.asset.file.attach(io: Rails.root.join('spec/fixtures/files/test.jpg').open, filename: 'test.jpg')
      end
      allow(ActiveStorage::Blob).to receive(:create_and_upload!).and_wrap_original do |method, **args|
        method.call(**args).tap { |blob| uploaded_keys << blob.key }
      end
    end

    it 'copies the files' do
      expect(service_call.succeed?).to be true
      expect(new_values[asset_cell.repository_column_id].asset.file).to be_attached
      expect(uploaded_keys).to all(satisfy { |key| ActiveStorage::Blob.service.exist?(key) })
    end

    context 'when a copied value must be unique' do
      before { column.update!(enforce_unique: true) }

      it 'fails before copying any file' do
        expect(service_call.errors).to have_key(:unique_cells)
        expect(uploaded_keys).to be_empty
      end
    end

    context 'when copying a later file fails' do
      before do
        calls = 0
        allow_any_instance_of(Asset).to receive(:duplicate).and_wrap_original do |method, **args|
          calls += 1
          raise ActiveRecord::RecordInvalid, Asset.new if calls == 2

          method.call(**args)
        end
      end

      it 'deletes the files already copied and creates nothing' do
        expect { service_call }.not_to(change(RepositoryRow, :count))
        expect(service_call.succeed?).to be false
        expect(uploaded_keys).not_to be_empty
        expect(uploaded_keys).to all(satisfy { |key| !ActiveStorage::Blob.service.exist?(key) })
      end
    end
  end

  context 'when the name is taken in a repository with unique names' do
    before { repository.update!(enforce_unique_item_names: true) }

    let(:params) { { repository_row: { name: 'original' } } }

    it 'returns the name error and creates nothing' do
      expect { service_call }.not_to(change(RepositoryRow, :count))
      expect(service_call.errors[:name]).to eq(['An item with this name already exists'])
    end
  end
end
