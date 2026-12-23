const ARCHIVED_COLUMNS = ['archived_on', 'archived_by'];
const DEFAULT_PINNED_COLUMNS = ['ag-Grid-ControlsColumn', 'active_reminders_count', 'name'];
const pinnedVisible = (column) => ({ ...column, pinned: 'left', hide: false });

export function archivedTableState(activeState) {
  const baseColumns = activeState?.columnsState || DEFAULT_PINNED_COLUMNS.map((colId) => ({ colId, pinned: 'left' }));

  const columnsState = baseColumns
    .filter((column) => !ARCHIVED_COLUMNS.includes(column.colId))
    .map((column) => (column.colId === 'name' ? pinnedVisible(column) : column));

  const nameIndex = columnsState.findIndex((column) => column.colId === 'name');
  columnsState.splice(nameIndex + 1, 0, ...ARCHIVED_COLUMNS.map((colId) => pinnedVisible({ colId })));

  return { ...activeState, columnsState };
}
