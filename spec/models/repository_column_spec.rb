# frozen_string_literal: true

require 'rails_helper'

describe RepositoryColumn, type: :model do
  let(:repository_column) { build :repository_column }

  it 'is valid' do
    expect(repository_column).to be_valid
  end

  it 'should be of class RepositoryColumn' do
    expect(subject.class).to eq RepositoryColumn
  end

  describe 'Database table' do
    it { should have_db_column :repository_id }
    it { should have_db_column :created_by_id }
    it { should have_db_column :name }
    it { should have_db_column :data_type }
    it { should have_db_column :created_at }
    it { should have_db_column :updated_at }
  end

  describe 'Relations' do
    it { should belong_to :repository }
    it { should belong_to(:created_by).class_name('User') }
    it { should have_many :repository_cells }
    it { should have_many :repository_rows }
    it { should have_many :repository_list_items }
  end

  describe 'Validations' do
    describe '#name' do
      it { is_expected.to validate_presence_of :name }
      it { is_expected.to(validate_length_of(:name).is_at_most(Constants::NAME_MAX_LENGTH)) }
      it { expect(repository_column).to validate_uniqueness_of(:name).scoped_to(:repository_id) }
    end

    describe '#created_by' do
      it { is_expected.to validate_presence_of :created_by }
    end

    describe '#repository' do
      it { is_expected.to validate_presence_of :repository }
    end

    describe '#data_type' do
      it { is_expected.to validate_presence_of :data_type }
    end
  end

  describe 'unique values settings' do
    let(:user) { create :user }
    let(:repository) { create :repository, created_by: user }
    let(:column) { create :repository_column, :text_type, repository: repository, created_by: user }
    let(:row) { create :repository_row, repository: repository, created_by: user }
    let(:archived_row) do
      create :repository_row, repository: repository, created_by: user,
                              archived: true, archived_on: Time.zone.now, archived_by: user
    end
    let!(:value) { RepositoryCell.create_with_value!(row, column, 'Lot 42', user).value }
    let!(:archived_value) { RepositoryCell.create_with_value!(archived_row, column, 'Lot 43', user).value }

    it 'adds the values of active items to the unique index when enabled' do
      column.update!(enforce_unique: true, unique_case_sensitive: false)

      expect(value.reload).to have_attributes(unique_column_id: column.id, unique_case_sensitive: false)
      expect(archived_value.reload).to have_attributes(unique_column_id: nil, unique_case_sensitive: false)
    end

    it 'removes the values from the unique index when disabled' do
      column.update!(enforce_unique: true)
      column.update!(enforce_unique: false)

      expect(value.reload).to have_attributes(unique_column_id: nil, unique_case_sensitive: false)
    end

    context 'with duplicate values' do
      before do
        RepositoryCell.create_with_value!(create(:repository_row, repository: repository, created_by: user),
                                          column, 'lot 42', user)
      end

      it 'cannot be enabled case insensitively' do
        expect(column.update(enforce_unique: true, unique_case_sensitive: false)).to be false
        expect(column.errors.of_kind?(:enforce_unique, :duplicates_exist)).to be true
      end

      it 'can be enabled case sensitively' do
        expect(column.update(enforce_unique: true, unique_case_sensitive: true)).to be true
      end

      it 'cannot be made case insensitive' do
        column.update!(enforce_unique: true, unique_case_sensitive: true)

        expect(column.update(unique_case_sensitive: false)).to be false
      end
    end
  end

  describe '.delimiter_char' do
    context 'when is set' do
      before do
        repository_column.metadata['delimiter'] = 'space'
        repository_column.save
      end

      it 'returns appropriate delimiter char' do
        expect(repository_column.delimiter_char).to eq(' ')
      end
    end

    context 'when is not set' do
      it 'returns default new line char if not set' do
        expect(repository_column.delimiter_char).to eq("\n")
      end
    end
  end
end
