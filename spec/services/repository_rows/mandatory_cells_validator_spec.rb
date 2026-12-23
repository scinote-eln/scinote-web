# frozen_string_literal: true

require 'rails_helper'

describe RepositoryRows::MandatoryCellsValidator do
  let(:user) { create :user }
  let(:team) { create :team, created_by: user }
  let(:repository) { create :repository, team: team, created_by: user }
  let!(:text_column) { create :repository_column, :text_type, repository: repository, mandatory: true }
  let!(:optional_column) { create :repository_column, :text_type, repository: repository }

  def missing(**args)
    described_class.call(repository: repository, **args)
  end

  it 'reports mandatory columns absent from the payload' do
    expect(missing(cells: {})).to eq [text_column]
  end

  it 'ignores optional columns' do
    expect(missing(cells: { text_column.id => 'x' })).to be_empty
  end

  it 'treats whitespace-only text as blank' do
    expect(missing(cells: { text_column.id.to_s => '   ' })).to eq [text_column]
  end

  it 'still returns missing columns when the inventory integrity flag is off' do
    allow(RepositoryBase).to receive(:inventory_integrity_enabled?).and_return(false)
    expect(missing(cells: {})).to eq [text_column]
  end

  it 'narrows the check to the given columns' do
    expect(missing(cells: {}, columns: [optional_column])).to be_empty
  end

  context 'with a list column' do
    let!(:text_column) { create :repository_column, :list_type, repository: repository, mandatory: true }
    let(:item) { create :repository_list_item, repository_column: text_column }
    let(:foreign_item) { create :repository_list_item, repository_column: optional_column }

    it 'accepts an item of this column' do
      expect(missing(cells: { text_column.id => item.id.to_s })).to be_empty
    end

    it 'treats an item of another column as blank' do
      expect(missing(cells: { text_column.id => foreign_item.id.to_s })).to eq [text_column]
    end
  end

  context 'with a checklist column' do
    let!(:text_column) { create :repository_column, :checklist_type, repository: repository, mandatory: true }
    let(:item) { create :repository_checklist_item, repository_column: text_column }

    it 'treats an empty selection as blank' do
      expect(missing(cells: { text_column.id => '[]' })).to eq [text_column]
    end

    it 'accepts selected items given as JSON' do
      expect(missing(cells: { text_column.id => [item.id].to_json })).to be_empty
    end
  end

  context 'with a date range column' do
    let!(:text_column) { create :repository_column, :date_range_type, repository: repository, mandatory: true }

    it 'treats a range without an end as blank' do
      expect(missing(cells: { text_column.id => { start_time: '2026-01-01', end_time: '' } })).to eq [text_column]
    end

    it 'accepts a complete range' do
      expect(missing(cells: { text_column.id => { start_time: '2026-01-01', end_time: '2026-01-02' } })).to be_empty
    end
  end

  context 'with an existing row' do
    let(:row) { create :repository_row, repository: repository, created_by: user, last_modified_by: user }

    before { RepositoryCell.create_with_value!(row, text_column, 'filled', user) }

    it 'falls back to the persisted cell when the payload omits the column' do
      expect(missing(cells: {}, existing_row: row)).to be_empty
    end

    it 'lets a blank payload override the persisted cell' do
      expect(missing(cells: { text_column.id => '' }, existing_row: row)).to eq [text_column]
    end

    it 'treats a cell marked for import erasure as blank' do
      row.repository_cells.each { |cell| cell.to_destroy = true }
      expect(missing(existing_row: row)).to eq [text_column]
    end
  end
end
