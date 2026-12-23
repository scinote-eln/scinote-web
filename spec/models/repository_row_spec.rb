# frozen_string_literal: true

require 'rails_helper'

describe RepositoryRow, type: :model do
  let(:repository_row) { build :repository_row }

  it 'is valid' do
    expect(repository_row).to be_valid
  end

  it 'should be of class RepositoryRow' do
    expect(subject.class).to eq RepositoryRow
  end

  describe 'Database table' do
    it { should have_db_column :repository_id }
    it { should have_db_column :created_by_id }
    it { should have_db_column :last_modified_by_id }
    it { should have_db_column :name }
    it { should have_db_column :created_at }
    it { should have_db_column :updated_at }
    it { should have_db_column :parent_connections_count }
    it { should have_db_column :child_connections_count }
  end

  describe 'Relations' do
    it { should belong_to(:repository) }
    it { should belong_to(:created_by).class_name('User') }
    it { should belong_to(:last_modified_by).class_name('User') }
    it { should have_many :repository_cells }
    it { should have_many :repository_columns }
    it { should have_many :my_module_repository_rows }
    it { should have_many :my_modules }
    it { should have_many :calendar_events }
    it { should have_many(:child_connections).class_name('RepositoryRowConnection').with_foreign_key('parent_id').dependent(:destroy).inverse_of(:parent) }
    it { should have_many(:child_repository_rows).through(:child_connections).source(:child) }
    it { should have_many(:parent_connections).class_name('RepositoryRowConnection').with_foreign_key('child_id').dependent(:destroy).inverse_of(:child) }
    it { should have_many(:parent_repository_rows).through(:parent_connections).source(:parent) }
  end

  describe 'Validations' do
    describe '#name' do
      it { is_expected.to validate_presence_of :name }
      it { is_expected.to(validate_length_of(:name).is_at_most(Constants::NAME_MAX_LENGTH)) }
    end

    describe '#created_by' do
      it { is_expected.to validate_presence_of :created_by }
    end

    describe 'unique name within inventory' do
      let(:user) { create :user }
      let(:repository) { create :repository, created_by: user, enforce_unique_item_names: true }
      let!(:existing_row) { create :repository_row, name: 'Sample A', repository: repository, created_by: user }
      let(:new_row) { build :repository_row, repository: repository, created_by: user }

      it 'rejects a duplicate name case-insensitively and ignoring surrounding whitespace' do
        new_row.name = '  sample a '

        expect(new_row).not_to be_valid
        expect(new_row.errors.of_kind?(:name, :not_unique)).to be true
        expect(new_row.errors.messages_for(:name)).to include('An item with this name already exists')
      end

      context 'when case sensitive' do
        before { repository.update!(unique_item_names_case_sensitive: true) }

        it 'allows a name differing only in case' do
          new_row.name = 'sample a'

          expect(new_row).to be_valid
        end

        it 'rejects an exact duplicate' do
          new_row.name = ' Sample A '

          expect(new_row).not_to be_valid
        end
      end

      it 'treats a legacy name stored with surrounding whitespace as different, as the scan does' do
        existing_row.update_column(:name, "  Sample A\t")
        new_row.name = 'sample a'

        expect(new_row).to be_valid

        new_row.save!
        expect(RepositoryRows::UniquenessConflictsScanService.new(repository).call).to be_empty
      end

      it 'ignores archived items when checking an active item' do
        existing_row.update!(archived: true, archived_on: Time.zone.now, archived_by: user)
        new_row.name = 'Sample A'

        expect(new_row).to be_valid
      end

      it 'rejects restoring an archived item whose name is taken' do
        existing_row.update!(archived: true, archived_on: Time.zone.now, archived_by: user)
        create :repository_row, name: 'Sample A', repository: repository, created_by: user

        expect { existing_row.restore!(user) }.to raise_error(ActiveRecord::RecordInvalid)
      end

      it 'does not check uniqueness of archived items' do
        archived_row = create :repository_row, name: 'Sample B', repository: repository, created_by: user,
                                               archived: true, archived_on: Time.zone.now, archived_by: user
        create :repository_row, name: 'Sample C', repository: repository, created_by: user,
                                archived: true, archived_on: Time.zone.now, archived_by: user

        archived_row.name = 'sample a'
        expect(archived_row).to be_valid

        archived_row.name = 'sample c'
        expect(archived_row).to be_valid
      end

      it 'allows a different name' do
        new_row.name = 'Sample B'

        expect(new_row).to be_valid
      end

      it 'allows the same name in another inventory' do
        other_row = build :repository_row, name: 'Sample A', created_by: user,
                                           repository: create(:repository, created_by: user,
                                                                           enforce_unique_item_names: true)

        expect(other_row).to be_valid
      end

      it 'does not block saving an existing row whose name did not change' do
        repository.update!(enforce_unique_item_names: false)
        duplicate = create :repository_row, name: 'Sample A', repository: repository, created_by: user
        # Skip callbacks, since enabling the setting with duplicates present fails on the unique index
        repository.update_column(:enforce_unique_item_names, true)

        duplicate.reload.last_modified_by = user
        expect(duplicate).to be_valid
      end

      it 'does not apply when the inventory does not enforce unique names' do
        repository.update!(enforce_unique_item_names: false)
        new_row.name = 'Sample A'

        expect(new_row).to be_valid
      end

      it 'still applies when inventory integrity is disabled' do
        allow(RepositoryBase).to receive(:inventory_integrity_enabled?).and_return(false)
        new_row.name = 'Sample A'

        expect(new_row).not_to be_valid
      end
    end
  end

  describe 'unique text values on archive' do
    let(:user) { create :user }
    let(:repository) { create :repository, created_by: user }
    let(:column) { create :repository_column, :text_type, repository: repository, created_by: user, enforce_unique: true }
    let(:row) { create :repository_row, repository: repository, created_by: user }
    let!(:value) { RepositoryCell.create_with_value!(row, column, 'Lot 42', user).value }

    it 'removes the values from the unique index when archived and adds them back when restored' do
      row.archive!(user)
      expect(value.reload.unique_column_id).to be_nil

      row.restore!(user)
      expect(value.reload.unique_column_id).to eq(column.id)
    end
  end

  describe 'unique name settings' do
    let(:user) { create :user }
    let(:repository) { create :repository, created_by: user, enforce_unique_item_names: true }

    it 'copies the inventory settings on create' do
      repository.update!(unique_item_names_case_sensitive: true)
      row = create :repository_row, repository: repository, created_by: user

      expect(row).to have_attributes(enforce_unique_name: true, unique_name_case_sensitive: true)
    end

    it 'overrides settings passed in with the attributes' do
      repository.update!(enforce_unique_item_names: false)
      row = create :repository_row, repository: repository, created_by: user,
                                    enforce_unique_name: true, unique_name_case_sensitive: true

      expect(row).to have_attributes(enforce_unique_name: false, unique_name_case_sensitive: false)
    end

    it 'does not enforce names in snapshots' do
      snapshot = create :repository_snapshot, original_repository: repository, created_by: user
      row = create :repository_row, repository: snapshot, created_by: user

      expect(row.enforce_unique_name).to be false
    end
  end

  describe '.archived' do
    context 'when archived' do
      let(:repository_row) { build :repository_row, :archived }
      it 'returns true' do
        expect(repository_row.archived).to be_truthy
      end
    end

    context 'when not archived' do
      context 'when parent not archived' do
        let(:repository_row) { build :repository_row }

        it 'returns false' do
          expect(repository_row.archived).to be_falsey
        end
      end

      context 'when parent archived' do
        let(:repository_row) { build :repository_row, repository: archived_repository }
        let(:archived_repository) { create :repository, :archived }

        it 'returns true' do
          expect(repository_row.archived).to be_truthy
        end
      end
    end
  end

  describe '.archived?' do
    context 'when archived' do
      let(:repository_row) { build :repository_row, :archived }
      it 'returns true' do
        expect(repository_row.archived?).to be_truthy
      end
    end

    context 'when not archived' do
      context 'when parent not archived' do
        let(:repository_row) { build :repository_row }

        it 'returns false' do
          expect(repository_row.archived?).to be_falsey
        end
      end

      context 'when parent archived' do
        let(:repository_row) { build :repository_row, repository: archived_repository }
        let(:archived_repository) { create :repository, :archived }

        it 'returns true' do
          expect(repository_row.archived?).to be_truthy
        end
      end
    end
  end

  describe '.archived_by' do
    context 'when archived' do
      let(:repository_row) { build :repository_row, :archived }
      it 'returns user' do
        expect(repository_row.archived_by).to be_instance_of User
      end
    end

    context 'when not archived' do
      context 'when parent not archived' do
        let(:repository_row) { build :repository_row }

        it 'returns nil' do
          expect(repository_row.archived_by).to be_nil
        end
      end

      context 'when parent archived' do
        let(:repository_row) { build :repository_row, repository: archived_repository }
        let(:archived_repository) { create :repository, :archived }

        it 'returns repository archived_by user' do
          expect(repository_row.archived_by).to be_eql(archived_repository.archived_by)
        end
      end
    end
  end

  describe '.archived_on' do
    context 'when archived' do
      let(:repository_row) { build :repository_row, :archived }
      it 'returns time' do
        expect(repository_row.archived_on).not_to be_nil
      end
    end

    context 'when not archived' do
      context 'when parent not archived' do
        let(:repository_row) { build :repository_row }

        it 'returns nil' do
          expect(repository_row.archived_on).to be_nil
        end
      end

      context 'when parent archived' do
        let(:repository_row) { create :repository_row, repository: archived_repository }
        let(:archived_repository) { create :repository, :archived }

        it 'returns times of archiving parent' do
          expect(repository_row.archived_on).to be_eql(archived_repository.archived_on)
        end
      end
    end
  end

  describe '.relationship_count' do
    context 'when first created' do
      let(:repository_row) { create :repository_row }
      it 'returns zero' do
        expect(repository_row.relationship_count).to be_zero
      end
    end

    context 'when it has only parents' do
      let(:nbr_of_parents) { 3 }
      let(:repository_row) { create :repository_row, :with_parents, nbr_of_parents: nbr_of_parents }

      it 'returns the number of parents' do
        expect(repository_row.relationship_count).to be_eql(nbr_of_parents)
      end
    end

    context 'when it has only children' do
      let(:nbr_of_children) { 4 }
      let(:repository_row) { create :repository_row, :with_children, nbr_of_children: nbr_of_children }

      it 'returns the number of children' do
        expect(repository_row.relationship_count).to be_eql(nbr_of_children)
      end
    end

    context 'when it has both children and parents' do
      let(:nbr_of_children) { 4 }
      let(:nbr_of_parents) { 5 }
      let(:repository_row) { create :repository_row,
                                    :with_children,
                                    :with_parents,
                                    nbr_of_parents: nbr_of_parents,
                                    nbr_of_children: nbr_of_children }

      it 'returns the total sum of children and parents' do
        expect(repository_row.relationship_count).to be_eql(nbr_of_children + nbr_of_parents)
      end
    end
  end

  describe '#snapshot?' do
    let(:row) { described_class.new }

    it 'is false for a regular row' do
      expect(row).not_to be_snapshot
    end

    it 'is true for a read-only row even without snapshot_at' do
      row.readonly!

      expect(row).to be_snapshot
    end

    it 'is true when snapshot_at is set' do
      row.snapshot_at = DateTime.current.to_s

      expect(row).to be_snapshot
    end
  end
end
