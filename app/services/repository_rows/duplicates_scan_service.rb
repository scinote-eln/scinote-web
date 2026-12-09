# frozen_string_literal: true

module RepositoryRows
  class DuplicatesScanService
    WHITESPACE = " \t\n\r\f\v"

    def initialize(repository)
      @repository = repository
    end

    def call
      return [] unless @repository.is_a?(Repository)

      ids = @repository.enforce_unique_item_names? ? name_duplicate_row_ids : []
      unique_text_columns.each { |column| ids.concat(text_duplicate_row_ids(column)) }
      ids.uniq
    end

    def duplicates_of(row)
      return [] unless @repository.is_a?(Repository)

      ids = []
      if @repository.enforce_unique_item_names?
        ids.concat(ids_with_same_value(@repository.repository_rows.active, 'repository_rows.name', row.name,
                                       @repository.unique_item_names_case_sensitive?))
      end
      unique_text_columns.each do |column|
        value = row.repository_cells.find_by(repository_column_id: column.id)&.value
        next unless value.is_a?(RepositoryTextValue)

        ids.concat(ids_with_same_value(active_text_rows(column), 'repository_text_values.data', value.data,
                                       column.unique_case_sensitive?))
      end
      ids.uniq - [row.id]
    end

    def name_duplicates?
      key = match_key('repository_rows.name', @repository.unique_item_names_case_sensitive?)
      duplicates_exist?(@repository.repository_rows.active, key)
    end

    def text_duplicates?(column)
      key = match_key('repository_text_values.data', column.unique_case_sensitive?)
      duplicates_exist?(active_text_rows(column), key)
    end

    def restore_conflicts(rows)
      return { name: false, columns: [] } unless @repository.is_a?(Repository)

      {
        name: @repository.enforce_unique_item_names? && name_restore_conflict?(rows),
        columns: unique_text_columns.select { |column| text_restore_conflict?(rows, column) }
      }
    end

    private

    def unique_text_columns
      @repository.repository_columns
                 .where(data_type: Extends::REPOSITORY_DATA_TYPES[:RepositoryTextValue])
                 .select(&:enforce_unique?)
    end

    def name_duplicate_row_ids
      key = match_key('repository_rows.name', @repository.unique_item_names_case_sensitive?)
      rows = @repository.repository_rows.active.select(:id, "#{key} AS match_key")
      duplicated_ids(rows)
    end

    def text_duplicate_row_ids(column)
      key = match_key('repository_text_values.data', column.unique_case_sensitive?)
      duplicated_ids(active_text_rows(column).select(:id, "#{key} AS match_key"))
    end

    # repository_text_values joins repository_cells itself, so the cells condition applies to the value's own cell
    def text_rows(column)
      RepositoryRow.joins(:repository_text_values)
                   .where(repository_rows: { repository_id: @repository.id })
                   .where(repository_cells: { repository_column_id: column.id })
    end

    def active_text_rows(column)
      text_rows(column).active
    end

    def duplicates_exist?(rows, key)
      rows.where("#{key} <> ''").group(Arel.sql(key)).having('COUNT(*) > 1').exists?
    end

    def name_restore_conflict?(rows)
      key = match_key('repository_rows.name', @repository.unique_item_names_case_sensitive?)
      restored_keys = rows.reorder(nil).pluck(Arel.sql(key))
      keys_conflict?(restored_keys, @repository.repository_rows.active.where.not(id: rows.select(:id)), key)
    end

    def text_restore_conflict?(rows, column)
      key = match_key('repository_text_values.data', column.unique_case_sensitive?)
      restored_keys = text_rows(column).where(id: rows.select(:id)).pluck(Arel.sql(key))
      keys_conflict?(restored_keys, active_text_rows(column).where.not(id: rows.select(:id)), key)
    end

    def keys_conflict?(restored_keys, other_rows, key)
      restored_keys = restored_keys.compact_blank
      return false if restored_keys.empty?
      return true if restored_keys.uniq.size != restored_keys.size

      other_rows.exists?(["#{key} IN (?)", restored_keys])
    end

    def ids_with_same_value(rows, column_sql, value, case_sensitive)
      value_key = match_key(RepositoryRow.connection.quote(value.to_s), case_sensitive)
      rows.where("#{match_key(column_sql, case_sensitive)} = #{value_key} AND #{value_key} <> ''").distinct.pluck(:id)
    end

    def match_key(column_sql, case_sensitive)
      trimmed = ActiveRecord::Base.sanitize_sql_array(["BTRIM(#{column_sql}, ?)", WHITESPACE])
      case_sensitive ? trimmed : "LOWER(#{trimmed})"
    end

    def duplicated_ids(rows)
      RepositoryRow.connection.select_values(<<~SQL.squish).map(&:to_i)
        SELECT id FROM (
          SELECT id, COUNT(*) OVER (PARTITION BY match_key) AS group_size
          FROM (#{rows.to_sql}) AS values_to_match
          WHERE match_key <> ''
        ) AS grouped
        WHERE group_size > 1
      SQL
    end
  end
end
