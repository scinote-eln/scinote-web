import axios from '../../packs/custom_axios.js';
import { check_uniqueness_repository_repository_rows_path } from '../../routes.js';

export default async function fetchUniquenessError(repositoryId, key, value, rowId = null) {
  const params = key === 'name' ? { name: value } : { repository_cells: { [key]: value } };
  if (rowId) params.repository_row_id = rowId;

  try {
    const { data } = await axios.post(check_uniqueness_repository_repository_rows_path(repositoryId), params);
    return (key === 'name' ? data.name?.[0] : data.unique_cells?.[key]?.[0]) || null;
  } catch {
    return null;
  }
}
