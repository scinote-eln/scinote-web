# frozen_string_literal: true

require 'rails_helper'

describe RepositoryRows::DuplicateValidationService do
  let(:user) { create :user }
  let(:team) { create :team, created_by: user }
  let(:repository) { create :repository, team: team, created_by: user }
  let!(:text_column) { create :repository_column, :text_type, repository: repository, created_by: user }
  let!(:row_one) { create :repository_row, name: 'Sample', repository: repository, created_by: user }
  let!(:row_two) { create :repository_row, name: 'Other', repository: repository, created_by: user }
  let(:service) { described_class.new(repository, [row_one, row_two]) }

  it 'passes when nothing is mandatory or unique' do
    expect(service.error).to be_nil
  end

  context 'with a mandatory column' do
    before { text_column.update!(mandatory: true) }

    it 'fails when one of the items has the mandatory column empty' do
      RepositoryCell.create_with_value!(row_one, text_column, 'filled', user)

      expect(service.error).to eq(:mandatory)
    end

    it 'passes when all items have the mandatory column filled' do
      RepositoryCell.create_with_value!(row_one, text_column, 'filled', user)
      RepositoryCell.create_with_value!(row_two, text_column, 'filled too', user)

      expect(service.error).to be_nil
    end

    it 'reports the mandatory failure before a unique one' do
      text_column.update!(enforce_unique: true)
      RepositoryCell.create_with_value!(row_one, text_column, 'filled', user)

      expect(service.error).to eq(:mandatory)
    end
  end

  context 'with a unique text column' do
    before { text_column.update!(enforce_unique: true) }

    it 'fails when an item has a value in it' do
      RepositoryCell.create_with_value!(row_two, text_column, 'Lot 42', user)

      expect(service.error).to eq(:unique)
    end

    it 'passes when the selected items have no value in it' do
      expect(service.error).to be_nil
    end

    it 'reports the column of a single item' do
      RepositoryCell.create_with_value!(row_one, text_column, 'Lot 42', user)

      expect(described_class.new(repository, [row_one]).unique_errors)
        .to eq(unique_cells: { text_column.id => ['An item with this value already exists'] })
    end
  end

  context 'with unique item names' do
    before { repository.update!(enforce_unique_item_names: true) }

    it 'passes when the duplicate names are free' do
      expect(service.error).to be_nil
    end

    it 'passes when the first numbered name is taken, as the next free number is used' do
      create :repository_row, name: 'sample (1)', repository: repository, created_by: user

      expect(service.error).to be_nil
      expect(described_class.new(repository, [row_one]).unique_errors).to eq({})
    end

    it 'does not check names when the repository does not enforce them' do
      repository.update!(enforce_unique_item_names: false)
      create :repository_row, name: 'Sample (1)', repository: repository, created_by: user

      expect(service.error).to be_nil
    end
  end

  describe '.duplicate_name' do
    let(:base_row) { create :repository_row, name: 'Sample', repository: repository, created_by: user }

    it 'adds (1) to a name without numbered copies' do
      expect(described_class.duplicate_name(repository, base_row.name)).to eq('Sample (1)')
    end

    it 'uses the next number after the highest taken one, ignoring case and archived state' do
      create :repository_row, name: 'sample (1)', repository: repository, created_by: user
      create :repository_row, name: 'Sample (3)', repository: repository, created_by: user, archived: true

      expect(described_class.duplicate_name(repository, base_row.name)).to eq('Sample (4)')
    end

    it 'skips reserved names and does not touch numbers already in the name' do
      expect(described_class.duplicate_name(repository, 'Batch (2024)', reserved: ['Batch (2024) (1)']))
        .to eq('Batch (2024) (2)')
    end

    it 'treats LIKE wildcards in the name literally' do
      create :repository_row, name: '50% (1)', repository: repository, created_by: user
      create :repository_row, name: '50X (7)', repository: repository, created_by: user

      expect(described_class.duplicate_name(repository, '50%')).to eq('50% (2)')
    end
  end
end
