module RepositoryRows
  class DuplicateValidationService
    # "Sample" -> "Sample (1)", then "Sample (2)", ... skipping numbers already used in the inventory (any case)
    def self.duplicate_name(repository, name, reserved: [])
      base = name.to_s.strip
      numbered = /\A#{Regexp.escape(base)} \((\d+)\)\z/i
      names = repository.repository_rows
                        .where('repository_rows.name ILIKE ?', "#{ActiveRecord::Base.sanitize_sql_like(base)} (%)")
                        .pluck(:name)
      numbers = (names + reserved).filter_map { |taken| taken.strip[numbered, 1]&.to_i }
      "#{base} (#{(numbers.max || 0) + 1})"
    end

    def initialize(repository, repository_rows)
      @repository = repository
      @repository_rows = repository_rows.to_a
      @row_ids = @repository_rows.map(&:id)
    end

    def error
      return :mandatory if mandatory_cells_missing?
      return :unique if unique_values_broken?

      nil
    end

    def unique_errors
      errors = {}
      name_message = I18n.t('activerecord.errors.models.repository_row.attributes.name.not_unique')
      errors[:name] = [name_message] if duplicate_names_taken?

      value_message = I18n.t('activerecord.errors.models.repository_text_value.attributes.data.not_unique')
      unique_cells = filled_unique_column_ids.index_with { [value_message] }
      errors[:unique_cells] = unique_cells if unique_cells.any?
      errors
    end

    def mandatory_cells_missing?
      mandatory_columns = @repository.repository_columns.where(mandatory: true).to_a
      return false if mandatory_columns.empty?

      ActiveRecord::Associations::Preloader.new(records: @repository_rows, associations: { repository_cells: :value }).call
      @repository_rows.any? do |row|
        MandatoryCellsValidator.call(repository: @repository, existing_row: row, columns: mandatory_columns).any?
      end
    end

    def unique_values_broken?
      duplicate_names_taken? || filled_unique_column_ids.any?
    end

    private

    def duplicate_names_taken?
      return false unless @repository.is_a?(Repository) && @repository.enforce_unique_item_names?

      reserved = []
      names = @repository_rows.map do |row|
        name = self.class.duplicate_name(@repository, row.name, reserved: reserved)
        reserved << name
        unique_name_key(name)
      end
      return true if names.uniq.size != names.size

      @repository.repository_rows
                 .active
                 .where(enforce_unique_name: true)
                 .exists?(["#{RepositoryRow::UNIQUE_NAME_KEY_SQL} IN (?)", names])
    end

    def unique_name_key(name)
      @repository.unique_item_names_case_sensitive? ? name : name.downcase
    end

    def filled_unique_column_ids
      @filled_unique_column_ids ||= begin
        unique_column_ids = @repository.repository_columns
                                       .where(data_type: :RepositoryTextValue)
                                       .select(&:enforce_unique?)
                                       .map(&:id)
        if unique_column_ids.empty?
          []
        else
          RepositoryCell.where(repository_row_id: @row_ids, repository_column_id: unique_column_ids)
                        .distinct
                        .pluck(:repository_column_id)
        end
      end
    end
  end
end
