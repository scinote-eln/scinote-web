import axios from '../../packs/custom_axios.js';
import cellRenderer from './renderers/cell_renderer.vue';
import nameRenderer from './renderers/name_renderer.vue';
import assignedRenderer from './renderers/assigned_renderer.vue';
import connectionsRenderer from './renderers/connections_renderer.vue';
import consumeRenderer from './renderers/consume_renderer.vue';
import remindersRenderer from './renderers/reminders_renderer.vue';
import {
  index_new_repository_repository_columns_path
} from '../../routes.js';

export default {
  components: {
    cellRenderer,
    nameRenderer,
    consumeRenderer,
    assignedRenderer,
    remindersRenderer,
    connectionsRenderer
  },
  data() {
    return {
      repositoryColumnsDef: []
    };
  },
  computed: {
    defaultRepositoryColumnsDef() {
      let columns = [];
      columns.push({
        field: 'active_reminders_count',
        headerComponentParams: {
          html: '<div class="sn-icon sn-icon-notifications"></div>'
        },
        headerName: this.i18n.t('repositories.table.reminders'),
        sortable: true,
        suppressColumnsToolPanel: true,
        cellRenderer: 'remindersRenderer',
        maxWidth: 80,
        minWidth: 80,
        pinned: 'left'
      });
      columns.push({
        field: 'name',
        headerName: this.i18n.t('repositories.table.row_name'),
        sortable: true,
        suppressColumnsToolPanel: true,
        cellRenderer: 'nameRenderer',
        cellRendererParams: {
          legacyId: -4,
          enforceUniqueNames: () => !!this.repositoryVersion?.attributes?.enforce_unique_item_names
        }
      });
      columns.push({
        field: 'code',
        headerName: this.i18n.t('repositories.table.id'),
        sortable: true,
        cellRendererParams: {
          legacyId: -3
        }
      });

      if (!this.repositoryVersion.attributes.is_snapshot) {
        columns.push({
          field: 'assigned_tasks_count',
          headerName: this.i18n.t('repositories.table.assigned'),
          sortable: true,
          hide: this.columnHidden,
          cellRenderer: 'assignedRenderer'
        });
      }

      columns.push({
        field: 'connections_count',
        headerName: this.i18n.t('repositories.table.relationships'),
        hide: this.columnHidden,
        cellRenderer: 'connectionsRenderer',
        cellRendererParams: {
          legacyId: -11
        }
      });
      columns.push({
        field: 'created_at',
        headerName: this.i18n.t('repositories.table.added_on'),
        sortable: true,
        hide: this.columnHidden,
        cellRendererParams: {
          legacyId: -6
        },
      });
      columns.push({
        field: 'created_by',
        headerName: this.i18n.t('repositories.table.added_by'),
        sortable: true,
        hide: this.columnHidden,
        cellRendererParams: {
          legacyId: -5
        },
      });
      columns.push({
        field: 'updated_at',
        headerName: this.i18n.t('repositories.table.updated_on'),
        sortable: true,
        hide: this.columnHidden,
        cellRendererParams: {
          legacyId: -7
        },
      });
      columns.push({
        field: 'last_modified_by',
        headerName: this.i18n.t('repositories.table.updated_by'),
        sortable: true,
        hide: this.columnHidden,
        cellRendererParams: {
          legacyId: -8
        },
      });
      if (this.currentViewMode === 'archived') {
        columns.push({
          field: 'archived_on',
          headerName: this.i18n.t('repositories.table.archived_on'),
          sortable: true,
          hide: this.columnHidden,
          cellRendererParams: {
            legacyId: -9
          },
        });
        columns.push({
          field: 'archived_by',
          headerName: this.i18n.t('repositories.table.archived_by'),
          sortable: true,
          hide: this.columnHidden,
          cellRendererParams: {
            legacyId: -10
          },
        });
      }
      return columns;
    },
    minWidth() {
      return {
        'RepositoryDateTimeValue': 220,
        'RepositoryTimeValue': 160,
        'RepositoryDateValue': 180,
        'RepositoryDateTimeRangeValue': 350,
        'RepositoryTimeRangeValue': 200,
        'RepositoryDateRangeValue': 250
      }
    }
  },
  mounted() {
    if (this.repositoryVersion) {
      this.loadRepositoryColumns();
    }
  },
  methods: {
    legacyColumnIds(visibleOnly = false) {
      const headerIDs = [];
      const activeConfig = this.$refs.repositoryTable.gridApi?.getColumnState();

      if (activeConfig) {
        const pinnedSorted = activeConfig.filter(column => column.pinned === 'left').concat(activeConfig.filter(column => column.pinned !== 'left'));
        pinnedSorted.forEach((column) => {
          if (visibleOnly && column.hide) return;

          const legacyId = this.repositoryColumnsDef.find((col) => col.field == column.colId)?.cellRendererParams?.legacyId;
          if (legacyId) {
            headerIDs.push(legacyId);
          }
        });
      }

      return headerIDs;
    },
    loadRepositoryColumns() {
      axios.get(index_new_repository_repository_columns_path(this.repositoryVersion.id))
        .then((response) => {
          let columns = [...this.defaultRepositoryColumnsDef];
          response.data.data.forEach((column) => {
            let field = `col_${column.id}`;
            if (column.attributes.data_type == 'RepositoryStockValue') {
              field = 'stock';
            }
            columns.push({
              field: field,
              headerName: column.attributes.name,
              sortable: true,
              cellRenderer: 'cellRenderer',
              hide: !(field == 'stock') && this.columnHidden,
              minWidth: this.minWidth[column.attributes.data_type] || 150,
              cellRendererParams: {
                repositoryId: this.repositoryVersion.id,
                columnId: column.id,
                columnDataType: column.attributes.data_type,
                legacyId: parseInt(column.id, 10),
                columnItems: column.attributes.column_items,
                metadata: column.attributes.metadata,
                mandatory: column.attributes.mandatory,
                enforceUnique: !!column.attributes.metadata?.enforce_unique,
                isMandatory: () => this.mandatoryColumns?.[field] ?? column.attributes.mandatory
              },
              headerComponentParams: {
                isMandatory: () => this.mandatoryColumns?.[field] ?? column.attributes.mandatory
              },
              suppressColumnsToolPanel: true
            });

            if (field == 'stock' && this.myModuleId && !this.repositoryVersion.attributes.is_snapshot) {
              columns.push({
                field: 'consumed_stock',
                headerName: this.i18n.t('repositories.table.row_consumption'),
                sortable: true,
                suppressColumnsToolPanel: true,
                cellRenderer: 'consumeRenderer',
                cellRendererParams: {
                  repositoryId: this.repositoryVersion.id,
                }
              });
            }
          });
          this.repositoryColumnsDef = columns;
        })
        .catch(() => {
          // TODO: Improve this, this is catching errors silently and is difficult to debug.

          // For private repositories we can't load the columns
          this.repositoryColumnsDef = [...this.defaultRepositoryColumnsDef];
        });
    }
  }
};
