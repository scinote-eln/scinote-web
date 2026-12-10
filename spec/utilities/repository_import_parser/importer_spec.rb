require 'rails_helper'

describe RepositoryImportParser::Importer do
  let(:user) { create :user }
  let(:team) { create :team, created_by: user }
  let!(:owner_role) { UserRole.find_by(name: I18n.t('user_roles.predefined.owner')) }
  let!(:team_assignment) { create_user_assignment(team, owner_role, user) }
  let(:repository) { create :repository, team: team, created_by: user }
  let!(:sample_group_column) do
    create :repository_column, repository: repository,
                               created_by: user,
                               name: 'Sample group',
                               data_type: 'RepositoryListValue'
  end
  let!(:sample_type_column) do
    create :repository_column, repository: repository,
                               created_by: user,
                               name: 'Sample type',
                               data_type: 'RepositoryListValue'
  end
  let!(:custom_column) do
    create :repository_column, repository: repository,
                               created_by: user,
                               name: 'Custom items',
                               data_type: 'RepositoryTextValue'
  end

  let(:sheet) do
    SpreadsheetParser.open_spreadsheet(file_fixture('export.csv').open)
  end
  let(:mappings) do
    { '0' => '-1',
      '1' => '',
      '2' => '',
      '3' => sample_group_column.id.to_s,
      '4' => sample_type_column.id.to_s,
      '5' => custom_column.id.to_s }
  end

  describe '#run/0' do
    let(:subject) do
      RepositoryImportParser::Importer.new(sheet, mappings, user, repository, true, true, false)
    end

    it 'return a message of imported records' do
      response = subject.run
      expect(response.keys).to include(:status, :total_rows_count, :created_rows_count,
                                       :updated_rows_count, :changes, :import_date)

      expect(response).to include(
        total_rows_count: 5,
        created_rows_count: 5,
        updated_rows_count: 0,
        status: :ok
      )

      expect(response[:changes][:data].count).to eq 5
    end

    it 'generate 5 new repository rows' do
      subject.run
      expect(repository.repository_rows.count).to eq 5
    end

    it 'generate 3 new repository list items on Sample group column' do
      subject.run
      column = repository.repository_columns.find_by_name('Sample group')
      expect(column.repository_list_items.count).to eq 3
      column.repository_list_items.each do |repository_item|
        expect(['group 1', 'group 2', 'group 3']).to include(repository_item.data)
      end
    end

    it 'generate 2 new repository list items on Sample type column' do
      subject.run
      column = repository.repository_columns.find_by_name('Sample type')
      expect(column.repository_list_items.count).to eq 2
      column.repository_list_items.each do |repository_item|
        expect(['type 1', 'type 2']).to include(repository_item.data)
      end
    end

    it 'assign custom columns to imported repository row' do
      subject.run
      row = repository.repository_rows.find_by_name('Sample 1')
      sample_group_cell = row.repository_cells
                             .find_by_repository_column_id(
                               sample_group_column.id
                             )
      sample_type_cell = row.repository_cells
                            .find_by_repository_column_id(
                              sample_type_column.id
                            )
      custom_column_cell = row.repository_cells
                              .find_by_repository_column_id(
                                custom_column.id
                              )
      expect(sample_group_cell.value.formatted).to eq 'group 1'
      expect(sample_type_cell.value.formatted).to eq 'type 2'
      expect(custom_column_cell.value.formatted).to eq 'test test'
    end

    context 'when a mandatory column is empty' do
      before { custom_column.update!(mandatory: true) }

      it 'skips rows with empty mandatory cells on import' do
        response = subject.run

        expect(response).to include(status: :ok, created_rows_count: 3)
        expect(repository.repository_rows.pluck(:name)).to match_array(['Sample 1', 'Sample 4', 'Sample 5'])
      end

      context 'with preview' do
        let(:subject) do
          RepositoryImportParser::Importer.new(sheet, mappings, user, repository, true, true, true)
        end

        it 'marks rows with empty mandatory cells as invalid' do
          rows = subject.run[:changes][:data].index_by { |row| row[:attributes][:name] }

          expect(rows['Sample 3'][:attributes]).to include(
            import_status: 'invalid',
            import_mandatory_missing: [custom_column.id.to_s]
          )
          expect(rows['Sample 1'][:attributes]).to include(import_status: 'created', import_mandatory_missing: [])
          expect(repository.repository_rows.count).to eq 0
        end

        it 'returns changed columns for new rows' do
          rows = subject.run[:changes][:data].index_by { |row| row[:attributes][:name] }

          expect(rows['Sample 4'][:attributes][:import_changed_columns]).to match_array(
            ['name', sample_group_column.id.to_s, sample_type_column.id.to_s, custom_column.id.to_s]
          )
        end
      end
    end

    context 'when an unmapped mandatory column has no value' do
      let!(:mandatory_column) do
        create :repository_column, repository: repository,
                                   created_by: user,
                                   name: 'Mandatory text',
                                   data_type: 'RepositoryTextValue',
                                   mandatory: true
      end

      it 'does not import any row' do
        response = subject.run

        expect(response).to include(status: :ok, created_rows_count: 0)
        expect(repository.repository_rows.count).to eq 0
      end
    end

    context 'when importing into unique columns' do
      let(:csv_rows) do
        [
          ['', 'Sample 1', 'Code A'],
          ['', 'sample 1 ', 'code b'],
          ['', 'Sample 3', ' Code B '],
          ['', 'Sample 4', ''],
          ['', 'Sample 5', '']
        ]
      end
      let(:csv_file) do
        file = Tempfile.new(['unique_import', '.csv'])
        file.write(CSV.generate { |csv| ([['Item ID', 'Name', 'Custom items']] + csv_rows).each { |row| csv << row } })
        file.rewind
        file
      end
      let(:sheet) { SpreadsheetParser.open_spreadsheet(csv_file) }
      let(:mappings) { { '0' => '0', '1' => '-1', '2' => custom_column.id.to_s } }
      let(:preview_importer) { RepositoryImportParser::Importer.new(sheet, mappings, user, repository, true, true, true) }
      let(:preview_rows) do
        preview_importer.run[:changes][:data].index_by { |row| row[:attributes][:name] }
      end

      before do
        repository.update!(enforce_unique_item_names: true)
        custom_column.update!(enforce_unique: true, unique_case_sensitive: false)
      end

      after { csv_file.close! }

      it 'marks all rows sharing a value in the file, ignoring case and surrounding whitespace' do
        expect(preview_rows['Sample 1'][:attributes]).to include(import_status: 'invalid',
                                                                 import_unique_violations: ['name'])
        expect(preview_rows['sample 1'][:attributes]).to include(
          import_status: 'invalid',
          import_unique_violations: match_array(['name', custom_column.id.to_s])
        )
        expect(preview_rows['Sample 3'][:attributes]).to include(import_status: 'invalid',
                                                                 import_unique_violations: [custom_column.id.to_s])
        expect(preview_rows['Sample 3'][:attributes][:import_message]).to eq 'duplicate value in unique column'
      end

      it 'does not treat empty values as duplicates' do
        expect(preview_rows['Sample 4'][:attributes]).to include(import_status: 'created', import_unique_violations: [])
        expect(preview_rows['Sample 5'][:attributes]).to include(import_status: 'created', import_unique_violations: [])
      end

      context 'when matching is case sensitive' do
        before do
          repository.update!(unique_item_names_case_sensitive: true)
          custom_column.update!(unique_case_sensitive: true)
        end

        it 'only marks values with the same letter case' do
          expect(preview_rows['Sample 1'][:attributes][:import_unique_violations]).to eq []
          expect(preview_rows['sample 1'][:attributes][:import_unique_violations]).to eq []
          expect(preview_rows['Sample 3'][:attributes][:import_unique_violations]).to eq []
        end
      end

      context 'when a value matches an existing item' do
        let!(:existing_row) { create :repository_row, repository: repository, created_by: user, name: 'Sample 5' }

        it 'marks the row' do
          expect(preview_rows['Sample 5'][:attributes]).to include(import_status: 'invalid',
                                                                   import_unique_violations: ['name'])
        end

        it 'does not mark the row when the existing item is archived' do
          existing_row.update!(archived: true, archived_by: user, archived_on: Time.zone.now)

          expect(preview_rows['Sample 5'][:attributes]).to include(import_status: 'created',
                                                                   import_unique_violations: [])
        end
      end

      context 'when a row updates an existing item with its unchanged value' do
        let!(:existing_row) { create :repository_row, repository: repository, created_by: user, name: 'Sample 5' }
        let(:csv_rows) { [[existing_row.code, 'Sample 5', ''], ['', 'Sample 6', '']] }

        it 'does not mark the row' do
          expect(preview_rows['Sample 5'][:attributes]).to include(import_status: 'unchanged',
                                                                   import_unique_violations: [])
        end
      end

      it 'does not import any row with a duplicate value' do
        response = RepositoryImportParser::Importer.new(sheet, mappings, user, repository, true, true, false).run

        expect(response).to include(status: :ok, created_rows_count: 2)
        expect(repository.repository_rows.pluck(:name)).to match_array(['Sample 4', 'Sample 5'])
      end
    end
  end

  describe 'with custom sheets' do
    let(:stock_column) { create :repository_column, :stock_type, repository: repository, created_by: user, name: 'Stock' }

    def sheet_for(csv)
      file = Tempfile.new(['import', '.csv'])
      file.write(csv)
      file.rewind
      @tempfiles = (@tempfiles || []) << file
      SpreadsheetParser.open_spreadsheet(file)
    end

    after { (@tempfiles || []).each(&:close!) }

    def importer(csv, mappings, preview: false)
      described_class.new(sheet_for(csv), mappings, user, repository, true, true, preview)
    end

    it 'returns an error when a column is mapped twice' do
      result = importer("Name,A,B\nr1,x,y\n",
                        { '0' => '-1', '1' => custom_column.id.to_s, '2' => custom_column.id.to_s }).run
      expect(result).to include(status: :error, created_rows_count: 0, updated_rows_count: 0, total_rows_count: 1)
      expect(repository.repository_rows.count).to eq 0
    end

    it 'ignores unmapped (do_not_import) columns and blank rows' do
      result = importer("Name,A,B\nr1,x,y\n,,\nr2,z,w\n",
                        { '0' => '-1', '1' => 'do_not_import', '2' => custom_column.id.to_s }).run
      expect(result).to include(status: :ok, created_rows_count: 2)
      expect(repository.repository_rows.pluck(:name)).to match_array(%w(r1 r2))
      expect(RepositoryTextValue.pluck(:data)).to match_array(%w(y w))
    end

    it 'updates existing rows matched by item id and counts them as updated' do
      row = create :repository_row, repository: repository, created_by: user, name: 'old'
      result = importer("ID,Name,Custom\n#{RepositoryRow::ID_PREFIX}#{row.id},new name,hello\n",
                        { '0' => '0', '1' => '-1', '2' => custom_column.id.to_s }).run
      expect(result).to include(status: :ok, created_rows_count: 0, updated_rows_count: 1)
      expect(row.reload.name).to eq 'new name'
      expect(row.repository_cells.find_by(repository_column: custom_column).value.data).to eq 'hello'
    end

    it 'updates an existing cell value' do
      row = create :repository_row, repository: repository, created_by: user, name: 'keep'
      cell = RepositoryCell.create!(repository_row: row, repository_column: custom_column,
                                    value: RepositoryTextValue.new(data: 'before', created_by: user,
                                                                   last_modified_by: user))
      importer("ID,Name,Custom\n#{RepositoryRow::ID_PREFIX}#{row.id},keep,after\n",
               { '0' => '0', '1' => '-1', '2' => custom_column.id.to_s }).run
      expect(cell.reload.value.data).to eq 'after'
    end

    it 'erases an existing cell when the incoming cell is empty' do
      row = create :repository_row, repository: repository, created_by: user, name: 'keep'
      cell = RepositoryCell.create!(repository_row: row, repository_column: custom_column,
                                    value: RepositoryTextValue.new(data: 'before', created_by: user,
                                                                   last_modified_by: user))
      importer("ID,Name,Custom\n#{RepositoryRow::ID_PREFIX}#{row.id},keep,\n",
               { '0' => '0', '1' => '-1', '2' => custom_column.id.to_s }).run
      expect(RepositoryCell.exists?(cell.id)).to be false
    end

    it 'skips archived rows' do
      row = create :repository_row, :archived, repository: repository, created_by: user, name: 'archived'
      result = importer("ID,Name\n#{RepositoryRow::ID_PREFIX}#{row.id},changed\n", { '0' => '0', '1' => '-1' }).run
      expect(result).to include(created_rows_count: 0, updated_rows_count: 0)
      expect(row.reload.name).to eq 'archived'
    end

    it 'does not create rows for unknown ids' do
      result = importer("ID,Name\n#{RepositoryRow::ID_PREFIX}999999,ghost\n", { '0' => '0', '1' => '-1' }).run
      expect(result).to include(status: :ok, created_rows_count: 0, updated_rows_count: 0)
      expect(repository.repository_rows.count).to eq 0
    end

    it 'reports unknown ids as invalid in preview' do
      result = importer("ID,Name\n#{RepositoryRow::ID_PREFIX}999999,ghost\n", { '0' => '0', '1' => '-1' },
                        preview: true).run
      statuses = result[:changes][:data].map { |r| r[:attributes][:import_status] }
      expect(statuses).to eq ['invalid']
    end

    context 'when a record fails to save' do
      before do
        failing = RepositoryTextValue.new.tap { |v| v.errors.add(:data, 'is broken') }
        allow(RepositoryTextValue).to receive(:import_from_text).and_call_original
        allow(RepositoryTextValue).to receive(:import_from_text).with('bad', any_args)
                                                                .and_raise(ActiveRecord::RecordInvalid.new(failing))
      end

      it 'reports the row as invalid in preview instead of dropping it' do
        result = importer("Name,Custom\nr1,ok\nr2,bad\n", { '0' => '-1', '1' => custom_column.id.to_s },
                          preview: true).run
        rows = result[:changes][:data].to_h { |r| [r[:attributes][:name], r[:attributes]] }
        expect(rows.keys).to eq %w(r1 r2)
        expect(rows['r2']).to include(import_status: 'invalid', import_message: 'data is broken')
        expect(result).to include(created_rows_count: 1, total_rows_count: 2)
      end

      it 'rolls the row back and does not count it on a real import' do
        result = importer("Name,Custom\nr1,ok\nr2,bad\n", { '0' => '-1', '1' => custom_column.id.to_s }).run
        expect(result).to include(created_rows_count: 1, updated_rows_count: 0)
        expect(repository.repository_rows.pluck(:name)).to eq ['r1']
      end
    end

    it 'gives unsaved preview rows unique ids that cannot match a real item' do
      row = create :repository_row, repository: repository, created_by: user, name: 'existing'
      result = importer("ID,Name\n#{RepositoryRow::ID_PREFIX}#{row.id},existing\n" \
                        "#{RepositoryRow::ID_PREFIX}999999,ghost\n,new one\n",
                        { '0' => '0', '1' => '-1' }, preview: true).run
      ids = result[:changes][:data].to_h { |r| [r[:attributes][:name], r[:id]] }
      expect(ids['existing']).to eq row.id.to_s
      expect(ids.except('existing').values).to all(start_with('preview-'))
      expect(ids.values.uniq.size).to eq 3
    end

    it 'does not persist anything in preview but reports created rows' do
      result = importer("Name,Custom\nr1,x\nr2,y\n", { '0' => '-1', '1' => custom_column.id.to_s },
                        preview: true).run
      expect(result).to include(status: :ok, created_rows_count: 2, total_rows_count: 2)
      expect(repository.repository_rows.count).to eq 0
      expect(result[:changes][:data].size).to eq 2
    end

    it 'flags incorrectly formatted values as invalid in preview' do
      number = create :repository_column, repository: repository, created_by: user, name: 'Amount',
                                          data_type: 'RepositoryNumberValue'
      result = importer("Name,Amount\nr1,not-a-number\n", { '0' => '-1', '1' => number.id.to_s },
                        preview: true).run
      row = result[:changes][:data].first
      expect(row[:attributes][:import_status]).to eq 'invalid'
      expect(row[:attributes][:import_message]).to be_present
      expect(result[:created_rows_count]).to eq 0
    end

    it 'rolls the row back for incorrectly formatted values on a real import' do
      number = create :repository_column, repository: repository, created_by: user, name: 'Amount',
                                          data_type: 'RepositoryNumberValue'
      result = importer("Name,Amount\nr1,not-a-number\n", { '0' => '-1', '1' => number.id.to_s }).run
      expect(result[:created_rows_count]).to eq 0
      expect(repository.repository_rows.count).to eq 0
    end

    it 'imports numbers' do
      number = create :repository_column, repository: repository, created_by: user, name: 'Amount',
                                          data_type: 'RepositoryNumberValue'
      importer("Name,Amount\nr1,12.5\n", { '0' => '-1', '1' => number.id.to_s }).run
      row = repository.repository_rows.find_by(name: 'r1')
      expect(row.repository_cells.find_by(repository_column: number).value.data).to eq BigDecimal('12.5')
    end

    it 'imports stock values with units and updates them on a second import' do
      stock_column
      importer("Name,Stock\nr1,5 ml\n", { '0' => '-1', '1' => stock_column.id.to_s }).run
      row = repository.repository_rows.find_by(name: 'r1')
      value = row.repository_cells.find_by(repository_column: stock_column).value
      expect(value.amount).to eq 5
      expect(value.repository_stock_unit_item.data).to eq 'ml'

      importer("ID,Name,Stock\n#{RepositoryRow::ID_PREFIX}#{row.id},r1,8 ml\n",
               { '0' => '0', '1' => '-1', '2' => stock_column.id.to_s }).run
      expect(value.reload.amount).to eq 8
    end

    it 'zeroes an existing stock value when the incoming cell is empty' do
      stock_column
      importer("Name,Stock\nr1,5 ml\n", { '0' => '-1', '1' => stock_column.id.to_s }).run
      row = repository.repository_rows.find_by(name: 'r1')
      importer("ID,Name,Stock\n#{RepositoryRow::ID_PREFIX}#{row.id},r1,\n",
               { '0' => '0', '1' => '-1', '2' => stock_column.id.to_s }).run
      expect(row.repository_cells.find_by(repository_column: stock_column).value.amount).to eq 0
    end

    it 'updates an existing list cell to a new item' do
      importer("Name,Group\nr1,a\n", { '0' => '-1', '1' => sample_group_column.id.to_s }).run
      row = repository.repository_rows.find_by(name: 'r1')
      importer("ID,Name,Group\n#{RepositoryRow::ID_PREFIX}#{row.id},r1,b\n",
               { '0' => '0', '1' => '-1', '2' => sample_group_column.id.to_s }).run
      expect(row.repository_cells.find_by(repository_column: sample_group_column).value.formatted).to eq 'b'
    end
  end
end
