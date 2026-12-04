# frozen_string_literal: true

module RepositoryRows
  class MandatoryCellsValidator
    RANGE_TYPES = %w(RepositoryDateRangeValue RepositoryTimeRangeValue RepositoryDateTimeRangeValue).freeze

    def self.call(repository:, cells: {}, existing_row: nil, columns: nil)
      new(repository: repository, cells: cells, existing_row: existing_row, columns: columns).call
    end

    def initialize(repository:, cells: {}, existing_row: nil, columns: nil)
      @repository = repository
      @cells = normalize_cells(cells)
      @existing_row = existing_row
      @columns = columns
    end

    def call
      return [] unless RepositoryBase.inventory_integrity_enabled?

      mandatory_columns.reject { |column| filled?(column) }
    end

    private

    def mandatory_columns
      return @columns.select(&:mandatory?) if @columns

      @repository.repository_columns.where(mandatory: true).to_a
    end

    def filled?(column)
      key = column.id.to_s
      return !payload_blank?(column, @cells[key]) if @cells.key?(key)

      existing_cells_by_column[column.id].to_a.any? { |cell| !cell_blank?(cell) }
    end

    def existing_cells_by_column
      @existing_cells_by_column ||= @existing_row ? @existing_row.repository_cells.group_by(&:repository_column_id) : {}
    end

    def cell_blank?(cell)
      value = cell.value
      cell.to_destroy || cell.destroyed? || value.nil? || value.destroyed?
    end

    def payload_blank?(column, payload)
      payload = normalize_payload(payload)
      return true if payload.blank?

      case column.data_type
      when 'RepositoryListValue'
        !column.repository_list_items.exists?(id: payload)
      when 'RepositoryStatusValue'
        !column.repository_status_items.exists?(id: payload)
      when 'RepositoryChecklistValue'
        ids = Array(parse_json(payload)).compact_blank
        ids.empty? || !column.repository_checklist_items.exists?(id: ids)
      when 'RepositoryStockValue'
        payload.is_a?(Hash) && payload[:amount].blank?
      when 'RepositoryAssetValue'
        payload.is_a?(Hash) && payload[:file_data].blank?
      when *RANGE_TYPES
        data = parse_json(payload)
        data.is_a?(Hash) && (data[:start_time].blank? || data[:end_time].blank?)
      else
        false
      end
    end

    def normalize_cells(cells)
      cells = cells.to_unsafe_h if cells.respond_to?(:to_unsafe_h)
      (cells || {}).to_h.transform_keys(&:to_s)
    end

    def normalize_payload(payload)
      payload = payload.to_unsafe_h if payload.respond_to?(:to_unsafe_h)
      payload.is_a?(Hash) ? payload.with_indifferent_access : payload
    end

    def parse_json(payload)
      return payload unless payload.is_a?(String)

      parsed = JSON.parse(payload)
      parsed.is_a?(Hash) ? parsed.with_indifferent_access : parsed
    rescue JSON::ParserError
      payload
    end
  end
end
