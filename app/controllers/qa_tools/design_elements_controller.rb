# frozen_string_literal: true

module QaTools
  class DesignElementsController < ApplicationController
    def index; end

    def test_select
      render json: { data: [
        %w(1 One),
        %w(2 Two),
        %w(3 Three),
        %w(4 Four),
        %w(5 Five),
        %w(6 Six),
        %w(7 Seven),
        %w(8 Eight),
        %w(9 Nine),
        %w(10 Ten)
      ].select { |item| item[1].downcase.include?(params[:query].downcase) } }
    end

    def test_table
      query = [params[:search], params.dig(:filters, :query)].compact_blank.map(&:downcase)
      rows = test_table_rows.select { |row| query.all? { |q| row[:attributes][:name].downcase.include?(q) } }
      render json: {
        data: rows,
        meta: {
          current_page: 1,
          next_page: nil,
          prev_page: nil,
          total_pages: 1,
          total_count: rows.size
        }
      }
    end

    # Stub for the demo table's selection action bar: one of each action kind
    # the bar renders (emit, link, disabled with tooltip, group).
    def actions_toolbar
      count = JSON.parse(params[:items].presence || '[]').size
      render json: { actions: [
        { name: 'demoEdit', label: 'Edit', icon: 'sn-icon sn-icon-edit', type: :emit },
        { name: 'demoDuplicate', label: 'Duplicate', icon: 'sn-icon sn-icon-duplicate', type: :emit },
        { name: 'demoLink', label: 'Open link', icon: 'sn-icon sn-icon-open', type: :link,
          path: qa_tools_design_elements_path(anchor: 'de-table') },
        { name: 'demoDisabled', label: 'Disabled', icon: 'sn-icon sn-icon-locked-task', type: :emit,
          disabled: true, tooltip: 'Disabled actions show a tooltip' },
        { name: 'demoExport', label: 'Export', icon: 'sn-icon sn-icon-export', type: :group, actions: [
          { name: 'demoExportCsv', label: 'Export CSV', icon: 'sn-icon sn-icon-export', type: :emit },
          { name: 'demoExportXlsx', label: 'Export XLSX', icon: 'sn-icon sn-icon-export', type: :emit }
        ] },
        ({ name: 'demoArchive', label: "Archive #{count}", icon: 'sn-icon sn-icon-archive', type: :emit } if count.positive?)
      ].compact }
    end

    private

    def test_table_rows
      [
        { id: 1, type: 'test_rows', attributes: {
          name: 'One',
          permissions: { manage: true },
          description: nil,
          date: {
            value: I18n.l(DateTime.now, format: :default),
            value_formatted: I18n.l(DateTime.now, format: :full_date),
            editable: true
          }
        } },
        { id: 2, type: 'test_rows', attributes: {
          name: 'Two',
          permissions: { manage: true },
          description: '[@admin~1]',
          date: { editable: true }
        } },
        { id: 3, type: 'test_rows', attributes: {
          name: 'Three',
          permissions: { manage: true },
          description: 'Long long long long name Long long long long name Long long long long name Long long long long name',
          date: { editable: true }
        } },
        { id: 4, type: 'test_rows', attributes: {
          name: 'Four',
          permissions: { manage: false },
          date: { editable: true }
        } }
      ]
    end
  end
end
