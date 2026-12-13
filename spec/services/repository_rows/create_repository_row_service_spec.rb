# frozen_string_literal: true

require 'rails_helper'

describe RepositoryRows::CreateRepositoryRowService do
  let(:user) { create :user }
  let(:team) { create :team, created_by: user }
  let(:repository) { create :repository, team: team, created_by: user }
  let!(:column) { create :repository_column, :text_type, repository: repository }
  let!(:date_column) { create :repository_column, :date_type, repository: repository }
  let(:service_call) do
    RepositoryRows::CreateRepositoryRowService
      .call(repository: repository, user: user, params: params)
  end

  context 'when service succeed' do
    let(:params) do
      {
        repository_cells: Hash[column.id, 'some value'],
        repository_row: {
          name: 'repo name'
        }
      }
    end

    it 'creates new row' do
      expect { service_call }.to change(RepositoryRow, :count).by(1)
    end

    it 'creates new cell' do
      expect { service_call }.to change(RepositoryCell, :count).by(1)
    end

    it 'returns true for succeeded' do
      expect(service_call.succeed?).to be_truthy
    end
  end

  context 'with an authorized task' do
    let(:project) { create :project, team: team, created_by: user }
    let(:experiment) { create :experiment, project: project, created_by: user }
    let(:my_module) { create :my_module, experiment: experiment, created_by: user }
    let(:params) do
      { repository_cells: { column.id => 'some value' }, repository_row: { name: 'repo name' }, is_output: true }
    end
    let(:service_call) do
      RepositoryRows::CreateRepositoryRowService
        .call(repository: repository, user: user, params: params, my_module: my_module)
    end

    it 'creates the row, assigns it as task output and logs both activities' do
      expect { service_call }.to change(Activity, :count).by(2)

      row = service_call.repository_row
      expect(service_call.succeed?).to be(true)
      expect(row.my_module).to eq(my_module)
      expect(row.my_module_repository_rows.pluck(:my_module_id)).to eq([my_module.id])
      expect(Activity.order(:id).last(2).map(&:type_of)).to eq(%w(create_item_inventory assign_repository_record))
    end

    it 'ignores a my_module_id passed in params' do
      params[:my_module_id] = create(:my_module, experiment: experiment, created_by: user).id

      expect(service_call.repository_row.my_module).to eq(my_module)
    end

    context 'when writing an activity raises' do
      before do
        allow(Activities::CreateActivityService).to receive(:call).and_raise(ActiveRecord::StatementInvalid, 'boom')
      end

      it 'persists no row, cells or assignment' do
        counts = -> { [RepositoryRow.count, RepositoryCell.count, MyModuleRepositoryRow.count, Activity.count] }
        before_counts = counts.call

        expect { service_call }.to raise_error(ActiveRecord::StatementInvalid)
        expect(counts.call).to eq(before_counts)
      end
    end

    context 'when the assignment fails' do
      before do
        invalid_assignment = MyModuleRepositoryRow.new
        invalid_assignment.errors.add(:base, 'Assignment failed')
        allow_any_instance_of(MyModuleRepositoryRow)
          .to receive(:save!).and_raise(ActiveRecord::RecordInvalid.new(invalid_assignment))
      end

      it 'rolls back the row, cells and activities' do
        expect { service_call }
          .not_to(change { [RepositoryRow.count, RepositoryCell.count, MyModuleRepositoryRow.count, Activity.count] })
      end

      it 'returns the assignment errors' do
        expect(service_call.succeed?).to be(false)
        expect(service_call.errors['my_module_repository_row']).to eq(['Assignment failed'])
      end
    end
  end

  context 'when service does not succeed' do
    context 'when repository_row is valid but cell is not' do
      let(:params) do
        {
          repository_cells: Hash[column.id, ''],
          repository_row: { name: '' }
        }
      end

      it 'reverts repository_row creation' do
        expect { service_call }.not_to(change(RepositoryRow, :count))
      end
    end

    context 'when stock payload has a blank amount' do
      let(:stock_column) { create :repository_column, :stock_type, repository: repository }
      let(:unit_item) { create :repository_stock_unit_item, repository_column: stock_column }
      let(:params) do
        {
          repository_cells: Hash[stock_column.id, { amount: '', unit_item_id: unit_item.id }],
          repository_row: { name: 'repo name' }
        }
      end

      it 'returns a validation error instead of raising' do
        expect(service_call.succeed?).to be_falsey
        expect(service_call.errors['repository_stock_value']).to be_present
      end

      it 'does not create a row' do
        expect { service_call }.not_to(change(RepositoryRow, :count))
      end
    end
  end

  context 'when mandatory column payload looks filled but is empty' do
    let(:list_column) { create :repository_column, :list_type, repository: repository, mandatory: true }
    let(:other_list_column) { create :repository_column, :list_type, repository: repository }
    let(:foreign_item) { create :repository_list_item, repository_column: other_list_column }
    let(:params) do
      {
        repository_cells: Hash[list_column.id, foreign_item.id.to_s],
        repository_row: { name: 'repo name' }
      }
    end

    it 'returns the mandatory column error' do
      expect(service_call.succeed?).to be_falsey
      expect(service_call.errors[:repository_cells])
        .to eq(list_column.id => [I18n.t('repositories.mandatory_column.missing_value', column: list_column.name)])
    end

    it 'does not create a row' do
      expect { service_call }.not_to(change(RepositoryRow, :count))
    end
  end

  context 'when repository has mandatory columns' do
    before { column.update!(mandatory: true) }

    context 'when mandatory cell is missing' do
      let(:params) do
        {
          repository_cells: Hash[date_column.id, '2026-11-11'],
          repository_row: { name: 'repo name' }
        }
      end

      it 'does not create a row' do
        expect { service_call }.not_to(change(RepositoryRow, :count))
      end

      it 'returns mandatory cell error' do
        expect(service_call.succeed?).to be_falsey
        expect(service_call.errors[:repository_cells]).to be_present
      end
    end

    context 'when mandatory cell is blank' do
      let(:params) do
        {
          repository_cells: Hash[column.id, ' '],
          repository_row: { name: 'repo name' }
        }
      end

      it 'does not create a row' do
        expect { service_call }.not_to(change(RepositoryRow, :count))
      end
    end

    context 'when mandatory cell is present' do
      let(:params) do
        {
          repository_cells: Hash[column.id, 'some value'],
          repository_row: { name: 'repo name' }
        }
      end

      it 'creates new row' do
        expect { service_call }.to change(RepositoryRow, :count).by(1)
      end
    end
  end

  # Simulates a concurrent request: the model validation passes, but the other row is already saved,
  # so the insert hits the unique index.
  context 'when a concurrent request saved the same name first' do
    let(:params) { { repository_row: { name: 'taken' } } }

    before do
      repository.update!(enforce_unique_item_names: true)
      create :repository_row, name: 'Taken', repository: repository, created_by: user
      allow_any_instance_of(RepositoryRow).to receive(:name_unique_in_repository)
    end

    it 'returns the name error and creates nothing' do
      expect { service_call }.not_to(change(RepositoryRow, :count))
      expect(service_call.errors[:name]).to eq(['An item with this name already exists'])
    end
  end

  context 'when a concurrent request saved the same unique value first' do
    let(:params) { { repository_row: { name: 'new' }, repository_cells: { column.id.to_s => 'Lot 42' } } }

    before do
      column.update!(enforce_unique: true)
      other_row = create :repository_row, name: 'other', repository: repository, created_by: user
      RepositoryCell.create_with_value!(other_row, column, 'Lot 42', user)
      allow_any_instance_of(RepositoryTextValue).to receive(:data_unique_in_column)
    end

    it 'returns the unique cell error and creates nothing' do
      expect { service_call }.not_to(change(RepositoryRow, :count))
      expect(service_call.errors[:unique_cells]).to eq(column.id => ['An item with this value already exists'])
    end
  end
end
