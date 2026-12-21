# frozen_string_literal: true

module RepositoryRows
  # Finds rows that break a uniqueness rule: same item name, or same value in a text column.
  # The duplicates report covers Repository#uniqueness_scan_targets with their requested case option.
  # Values are compared as stored (names and text values are stripped on save), case-insensitively unless the
  # setting says otherwise. Comparisons are built with Arel; user input is never interpolated into SQL.
  # name_taken? / text_value_taken? mirror the partial unique indexes (index_repository_rows_on_unique_name,
  # index_repository_text_values_on_unique_data), so they agree with what the database enforces.
  class UniquenessConflictsScanService
    NAME = RepositoryRow.arel_table[:name]
    TEXT_DATA = RepositoryTextValue.arel_table[:data]
    # Index key expressions of the stored records, as defined on the models
    UNIQUE_NAME_KEY = Arel.sql(RepositoryRow::UNIQUE_NAME_KEY_SQL)
    UNIQUE_DATA_KEY = Arel.sql(RepositoryTextValue::UNIQUE_DATA_KEY_SQL)

    def initialize(repository)
      @repository = repository
    end

    def call
      conflicts_by_target.values.flatten.uniq
    end

    def conflicts_by_target
      return {} unless @repository.is_a?(Repository)

      scan_targets.to_h { |target, case_sensitive| [target, target_conflicting_ids(target, case_sensitive)] }
    end

    def scan_targets
      @scan_targets ||= Repository.where(id: @repository.id).pick(:uniqueness_scan_targets).to_h
    end

    def conflicts_of(row)
      return [] unless @repository.is_a?(Repository)

      ids = []
      scan_targets.each do |target, case_sensitive|
        if target == Repository::UNIQUENESS_SCAN_NAME_TARGET
          ids.concat(matching_ids(active_rows, NAME, row.name, case_sensitive))
          next
        end

        column = scan_target_column(target)
        value = column && row.repository_cells.find_by(repository_column_id: column.id)&.value
        next unless value.is_a?(RepositoryTextValue)

        ids.concat(matching_ids(text_rows(column).active, TEXT_DATA, value.data, case_sensitive))
      end
      ids.uniq - [row.id]
    end

    # Whether enforcing unique names with the current settings would hit existing duplicates
    def name_conflicts?
      shared_key_exists?(active_rows, name_key)
    end

    # Whether enforcing unique values in the column with its current settings would hit existing duplicates
    def text_conflicts?(column)
      shared_key_exists?(text_rows(column).active, text_key(column))
    end

    def name_taken?(name, except_row_id: nil)
      value = name.to_s.strip
      return false if value.empty?

      rows = active_rows.where(enforce_unique_name: true)
      rows = rows.where.not(id: except_row_id) if except_row_id
      rows.where(UNIQUE_NAME_KEY.eq(value_key(value, names_case_sensitive?))).exists?
    end

    def text_value_taken?(column, data, except_value_id: nil)
      value = data.to_s.strip
      return false if value.empty?

      values = RepositoryTextValue.where(unique_column_id: column.id)
      values = values.where.not(id: except_value_id) if except_value_id
      values.where(UNIQUE_DATA_KEY.eq(md5(value_key(value, column.unique_case_sensitive?)))).exists?
    end

    def restore_conflicts(rows)
      return { name: false, columns: [] } unless @repository.is_a?(Repository)

      {
        name: @repository.enforce_unique_item_names? && name_restore_conflict?(rows),
        columns: unique_text_columns.select { |column| text_restore_conflict?(rows, column) }
      }
    end

    private

    def target_conflicting_ids(target, case_sensitive)
      return conflicting_ids(active_rows, match_key(NAME, case_sensitive)) if target == Repository::UNIQUENESS_SCAN_NAME_TARGET

      column = scan_target_column(target)
      column ? conflicting_ids(text_rows(column).active, match_key(TEXT_DATA, case_sensitive)) : []
    end

    def scan_target_column(target)
      @scan_target_columns ||= {}
      return @scan_target_columns[target] if @scan_target_columns.key?(target)

      @scan_target_columns[target] =
        @repository.repository_columns.find_by(id: target, data_type: Extends::REPOSITORY_DATA_TYPES[:RepositoryTextValue])
    end

    def names_case_sensitive?
      @repository.unique_item_names_case_sensitive?
    end

    def unique_text_columns
      @repository.repository_columns
                 .where(data_type: Extends::REPOSITORY_DATA_TYPES[:RepositoryTextValue])
                 .order(:id)
                 .select(&:enforce_unique?)
    end

    def active_rows
      @repository.repository_rows.active
    end

    def text_rows(column)
      @repository.repository_rows
                 .joins(:repository_text_values)
                 .where(repository_cells: { repository_column_id: column.id })
    end

    def name_key
      match_key(NAME, names_case_sensitive?)
    end

    def text_key(column)
      match_key(TEXT_DATA, column.unique_case_sensitive?)
    end

    def match_key(attribute, case_sensitive)
      case_sensitive ? attribute : lower(attribute)
    end

    def lower(node)
      Arel::Nodes::NamedFunction.new('LOWER', [node])
    end

    def md5(node)
      Arel::Nodes::NamedFunction.new('MD5', [node])
    end

    def value_key(value, case_sensitive)
      match_key(Arel::Nodes.build_quoted(value), case_sensitive)
    end

    # Matches on the comparison key (LOWER unless case sensitive). A blank value never matches.
    def same_value(attribute, value, case_sensitive)
      value = value.to_s
      return Arel::Nodes::False.new if value.empty?

      match_key(attribute, case_sensitive).eq(value_key(value, case_sensitive))
    end

    def matching_ids(rows, attribute, value, case_sensitive)
      rows.where(same_value(attribute, value, case_sensitive)).distinct.pluck(:id)
    end

    def shared_keys(rows, key)
      rows.where(key.not_eq('')).group(key).having(Arel.star.count.gt(1))
    end

    def shared_key_exists?(rows, key)
      shared_keys(rows, key).exists?
    end

    # Rows whose key is shared with at least one other row in the same relation.
    def conflicting_ids(rows, key)
      rows.where(key.in(shared_keys(rows, key).select(key).arel)).distinct.pluck(:id)
    end

    def name_restore_conflict?(rows)
      restored_keys = rows.reorder(nil).pluck(name_key)
      keys_conflict?(restored_keys, active_rows.where.not(id: rows.select(:id)), name_key)
    end

    def text_restore_conflict?(rows, column)
      restored_keys = text_rows(column).where(id: rows.select(:id)).pluck(text_key(column))
      keys_conflict?(restored_keys, text_rows(column).active.where.not(id: rows.select(:id)), text_key(column))
    end

    def keys_conflict?(restored_keys, other_rows, key)
      restored_keys = restored_keys.compact_blank
      return false if restored_keys.empty?
      return true if restored_keys.uniq.size != restored_keys.size

      other_rows.where(key.in(restored_keys)).exists?
    end
  end
end
