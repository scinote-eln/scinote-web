# frozen_string_literal: true

module RepositoryImportParser
  ImportRowResult = Struct.new(
    :row,
    :status,
    :message,
    :cell_errors,
    :changed_columns,
    :mandatory_missing,
    :unique_violations,
    keyword_init: true
  ) do
    def id
      row.persisted? ? row.id : (@preview_id ||= "preview-#{SecureRandom.uuid}")
    end
  end
end
