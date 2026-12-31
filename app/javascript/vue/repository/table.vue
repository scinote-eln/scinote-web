<template>
  <div class="h-full">
    <DataTable
      v-if="activeTableStateLoaded && (repositoryColumnsDef.length > 0 || (archived && currentViewMode == 'active'))"
      :columnDefs="repositoryColumnsDef"
      :tableId="'repository_table_' + repositoryId"
      :dataUrl="dataSource"
      ref="repositoryTable"
      :reloadingTable="reloadingTable"
      :toolbarActions="toolbarActions"
      :actionsUrl="toolbarActionsUrl"
      loadMethod="post"
      :postParams="tablePostParams"
      :enableBarcodeSearch="true"
      :fetchColumnsOnReload="true"
      :activePageUrl="activePageUrl"
      :archivedPageUrl="archivedPageUrl"
      :currentViewMode="currentViewMode"
      :customManageColumnsModal="ManageColumnsModal"
      :manageColumnsModalProps="manageColumnsModalProps"
      :manageColumnsDisabledTooltip="manageColumnsDisabledTooltip"
      :defaultTableState="defaultTableState"
      :skipSaveTableState="isArchivedView"
      :tableStatePermissions="tableStatePermissions"
      @reloadColumns="legacyReloadTableComponent"
      @tableStateSaved="onTableStateSaved"
      :objectArchived="archived"
      :hiddenDataMessage="i18n.t('repositories.show.no_active_repository_rows_archived_repository')"
      :noRowsMessage="isArchivedView ? i18n.t('repositories.show.no_rows.archived') : i18n.t('repositories.show.no_rows.active')"
      @showTextCell="showTextCellModal"
      @updateCell="updateCell"
      @uploadFile="uploadFile"
      @openStockModal="openStockModal"
      @updateRemindersCount="updateRemindersCount"
      @changeName="changeName"
      @tableReloaded="onTableReloaded"
      @applyFilters="applyFilters"
      @startCreate="startCreate"
      @importItems="importItems"
      @clearAllReminders="clearAllReminders"
      @assign="openAssignToTaskModal"
      @duplicate="duplicateRows"
      @exportRows="exportRows"
      @exportConsumption="exportConsumption"
      @printLabel="printLabel"
      @archive="archiveRows"
      @restore="restoreRows"
      @delete="deleteRows"
      @createEvent="createEvent"
    ></DataTable>
    <div v-else class="flex items-center justify-center w-full h-96 text-sn-grey-500">
      {{ i18n.t('repositories.show.laoding_table_configuration') }}
    </div>
    <teleport v-if="showDuplicatesBanner" to="#repositoryDuplicatesBanner">
      <DuplicatesBanner
        :count="conflictsCount"
        :modelValue="showDuplicates"
        :repositoryId="repositoryId"
        @update:modelValue="toggleShowDuplicates"
        @download="downloadDuplicates"
        @close="dismissDuplicatesBanner" />
    </teleport>
    <teleport to="body">
      <ImportRepositoryModal
        ref="importModal"
        :repository-url="repositoryUrl"
        @import-success="reloadingTable = true" />
      <TextCellModal
        v-if="textCellModalObject"
        :row="textCellModalObject.row"
        :colDef="textCellModalObject.colDef"
        :errorMessage="textCellModalObject.errorMessage"
        :uniquenessCheck="textCellUniquenessCheck"
        @updateCell="updateCell"
        @close="textCellModalObject = null"/>
      <StockValueModal
        v-if="stockValueModalUrl"
        :stockUrl="stockValueModalUrl"
        @updateStock="updateStock"
        @close="stockValueModalUrl = null"/>
      <ExportItemsModal
        v-if="exportParams"
        :repository="repositoryVersion"
        :params="exportParams"
        @close="exportParams = null"/>
      <ExportConsumptionModal
        v-if="exportStockConsumptionRows"
        :repository="repositoryVersion"
        :rows="exportStockConsumptionRows"
        @close="exportStockConsumptionRows = null"/>
      <PrintModal
        v-if="printLabelRows"
        :repositoryId="repositoryId"
        :rowIds="printLabelRows"
        @close="printLabelRows = null"/>
      <AssignToTasksModal
        v-if="assignToTasksModalRows"
        :rowsToAssign="assignToTasksModalRows"
        :repositoryId="repositoryId"
        @reloadTable="reloadingTable = true"
        @close="assignToTasksModalRows = null"/>
      <CreateEventModal
        v-if="createEventModalRow"
        :repositoryId="repositoryId"
        :repositoryRowId="createEventModalRow"
        @event:created="createEventModalRow = null"
        @close="createEventModalRow = null"/>
      <ConfirmationModal
        :title="i18n.t('repositories.modal_delete_record.title')"
        :description="deleteRowsDescription"
        confirmClass="btn btn-danger"
        :confirmText="i18n.t('repositories.modal_delete_record.delete')"
        e2eValue="invInventoryDeleteMD"
        ref="deleteRowsModal"
      ></ConfirmationModal>
    </teleport>
  </div>
</template>
<script>
import DataTable from '../shared/datatable/table.vue';
import axios from '../../packs/custom_axios.js';
import ColumnsMixin from './columns_mixin.js';
import TextCellModal from './modals/text_cell.vue';
import fetchUniquenessError from './uniqueness_check.js';
import StockValueModal from './modals/stock_value_modal.vue';
import ImportRepositoryModal from '../repositories/modals/import/container.vue';
import AssignToTasksModal from './modals/assign_to_tasks.vue';
import ExportItemsModal from './modals/export_items.vue';
import ExportConsumptionModal from './modals/export_stock_consumption_modal.vue';
import PrintModal from './modals/print_modal.vue';
import CreateEventModal from '../equipment_bookings/manage_modal.vue';
import RepositoryFilters from './filters.vue'
import DuplicatesBanner from './duplicates_banner.vue';
import ManageColumnsModal from './modals/manage_columns.vue';
import { buildTableState, FULL_TABLE_STATE_PERMISSIONS } from '../shared/datatable/table_state.js';
import { archivedTableState } from './archived_table_state.js';
import ConfirmationModal from '../shared/confirmation_modal.vue';

import {
  repository_table_index_ag_path,
  repository_path,
  repository_repository_row_path,
  repository_repository_row_repository_cell_path,
  rails_direct_uploads_path,
  team_repository_hide_reminders_path,
  actions_toolbar_repository_repository_rows_path,
  repository_copy_records_path,
  repository_archive_records_path,
  repository_restore_records_path,
  repository_delete_records_path,
  update_table_state_repository_path,
  export_duplicates_repository_path,
  dismiss_duplicates_banner_repository_path,
  user_setting_path
} from '../../routes.js';

export default {
  name: 'RepositoryTable',
  props: {
    repositoryId: Number,
    repositoryName: String,
    createUrl: String,
    activePageUrl: String,
    archivedPageUrl: String,
    currentViewMode: { type: String, default: 'active' },
    canManageRepository: { type: Boolean, default: false },
    canManageFilters: { type: Boolean, default: false },
    canEnforceTableState: { type: Boolean, default: false },
    uniquenessConflictsCount: { type: Number, default: 0 },
    trackDuplicates: { type: Boolean, default: false },
    duplicatesBannerDismissed: { type: Boolean, default: false },
    archived: { type: Boolean }
  },
  components: {
    DataTable,
    TextCellModal,
    StockValueModal,
    ImportRepositoryModal,
    RepositoryFilters,
    AssignToTasksModal,
    ExportItemsModal,
    ExportConsumptionModal,
    PrintModal,
    CreateEventModal,
    DuplicatesBanner,
    ConfirmationModal
  },
  mixins: [ColumnsMixin],
  data: () => ({
    ManageColumnsModal,
    repositoryVersion: null,
    mandatoryColumns: {},
    reloadingTable: false,
    textCellModalObject: null,
    stockValueModalUrl: null,
    hasActiveReminders: false,
    assignToTasksModalRows: null,
    exportParams: null,
    exportStockConsumptionRows: null,
    printLabelRows: null,
    createEventModalRow: null,
    currentPageRows: [],
    activeFilter: [],
    filtersResetKey: 0,
    showDuplicates: false,
    conflictsCount: 0,
    bannerDismissed: false,
    activeTableState: null,
    activeTableStateLoaded: false
  }),
  created() {
    window.repositoryTable = this;
    this.conflictsCount = this.uniquenessConflictsCount;
    this.bannerDismissed = this.duplicatesBannerDismissed;
    if (this.takeShowDuplicatesParam() && this.conflictsCount > 0) {
      this.bannerDismissed = false;
      this.showDuplicates = this.showDuplicatesBanner;
    }
    this.loadActiveTableState();
    this.loadRepository();
  },
  mounted() {
    if (!this.trackDuplicates) return;

    this.duplicatesSubscription = ActionCableConsumer.subscriptions.create(
      { channel: 'RepositoryDuplicatesChannel', repository_id: this.repositoryId },
      { received: (data) => this.setUniquenessConflictsCount(data.count, data.dismissed) }
    );
  },
  beforeUnmount() {
    delete window.repositoryTable;
    if (this.duplicatesSubscription) ActionCableConsumer.subscriptions.remove(this.duplicatesSubscription);
  },
  computed: {
    deleteRowsDescription() {
      return `<p>${this.i18n.t('repositories.modal_delete_record.notice')}</p>
              <p>${this.i18n.t('repositories.modal_delete_record.notice_warning_html')}</p>`;
    },
    showDuplicatesBanner() {
      return this.conflictsCount > 0 && !this.bannerDismissed && !this.archived && this.currentViewMode !== 'archived';
    },
    tablePostParams() {
      return {
        advanced_search: {
          filter_elements: this.activeFilter
        },
        show_duplicates: this.showDuplicatesBanner && this.showDuplicates
      };
    },
    enforceTableState() {
      return !!this.repositoryVersion?.attributes?.enforce_table_state;
    },
    isArchivedView() {
      return this.currentViewMode === 'archived';
    },
    enforcedTableState() {
      if (!this.enforceTableState) return null;

      return this.repositoryVersion?.attributes?.default_table_state || null;
    },
    activeViewPermissions() {
      if (!this.enforceTableState || this.canEnforceTableState) return { ...FULL_TABLE_STATE_PERMISSIONS };

      return {
        ...FULL_TABLE_STATE_PERMISSIONS,
        columnsVisibility: false,
        columnsOrder: false,
        columnsPinning: false
      };
    },
    defaultTableState() {
      if (!this.isArchivedView) return this.enforcedTableState;
      return archivedTableState(buildTableState(this.enforcedTableState, this.activeTableState, this.activeViewPermissions));
    },
    tableStatePermissions() {
      if (!this.isArchivedView) return this.activeViewPermissions;

      return {
        ...FULL_TABLE_STATE_PERMISSIONS,
        columnsVisibility: false,
        columnsOrder: false,
        columnsPinning: false
      };
    },
    manageColumnsDisabledTooltip() {
      if (this.isArchivedView) return this.i18n.t('repositories.archived_columns_locked_tooltip');

      return this.i18n.t('repositories.enforce_table_state.locked_tooltip');
    },
    textCellUniquenessCheck() {
      const { row, colDef } = this.textCellModalObject || {};
      if (!row || !colDef?.cellRendererParams?.enforceUnique) return null;

      const { repositoryId, columnId } = colDef.cellRendererParams;
      return (value) => fetchUniquenessError(repositoryId, columnId, value, row.id);
    },
    manageColumnsModalProps() {
      return {
        repositoryId: this.repositoryId,
        canManageColumns: this.canManageRepository,
        canEnforceTableState: this.canEnforceTableState,
        enforceTableState: this.enforceTableState,
        onEnforceTableStateChanged: this.setEnforcedTableState,
        mandatoryColumns: this.mandatoryColumns,
        onMandatoryChanged: this.setMandatoryColumn,
        canUpdateNameColumn: this.canManageRepository,
        enforceUniqueItemNames: !!this.repositoryVersion?.attributes?.enforce_unique_item_names,
        uniqueItemNamesCaseSensitive: !!this.repositoryVersion?.attributes?.unique_item_names_case_sensitive,
        onUniqueItemNamesChanged: this.setUniqueItemNamesSettings
      };
    },
    toolbarActions() {
      const left = [];
      const right = [];
      const isActiveView = this.currentViewMode !== 'archived';

      if (this.createUrl && isActiveView) {
        left.push({
          name: 'startCreate',
          icon: 'sn-icon sn-icon-new-task',
          label: this.i18n.t('repositories.add_new_record'),
          type: 'emit',
          path: this.createUrl,
          buttonStyle: 'btn btn-primary'
        });
        left.push({
          name: 'importItems',
          icon: 'sn-icon sn-icon-import',
          label: this.i18n.t('repositories.import_records.update_inventory'),
          type: 'emit',
          buttonStyle: 'btn btn-light'
        });
      }

      if (this.hasActiveReminders && isActiveView) {
        left.push({
          name: 'clearAllReminders',
          icon: 'fas fa-bell-slash',
          label: this.i18n.t('repositories.hide_reminders'),
          type: 'emit',
          buttonStyle: 'btn btn-light'
        });
      }

      right.push({
        name: 'filters',
        type: 'component',
        params: {
          componentRenderer: RepositoryFilters,
          repositoryId: this.repositoryId,
          canManageFilters: this.canManageFilters,
          resetKey: this.filtersResetKey
        }
      });

      return {
        left: left,
        right: right
      };
    },
    dataSource() {
      return repository_table_index_ag_path(this.repositoryId);
    },
    repositoryUrl() {
      return repository_path(this.repositoryId);
    },
    toolbarActionsUrl() {
      return actions_toolbar_repository_repository_rows_path(this.repositoryId)
    },
  },
  methods: {
    updateRowData(row) {
      // DataTable prepends unknown rows, so skip pushes for rows that aren't loaded
      if (!this.findLoadedRow(row.id)) return;

      this.$refs.repositoryTable.updateRowData(row);
      if ((row.attributes || row).active_reminders_count > 0) this.hasActiveReminders = true;
    },
    findLoadedRow(rowId) {
      return this.$refs.repositoryTable?.rowData?.find((r) => String(r.id) === String(rowId));
    },
    loadActiveTableState() {
      if (!this.isArchivedView) {
        this.activeTableStateLoaded = true;
        return;
      }

      axios.get(user_setting_path(`repository_table_${this.repositoryId}_active_table_state`))
        .then((response) => {
          this.activeTableState = response.data.value;
        })
        .catch(() => {
          // 404 when the user has no active view setup saved yet
        })
        .finally(() => {
          this.activeTableStateLoaded = true;
        });
    },
    loadRepository() {
      axios.get(this.repositoryUrl)
        .then((response) => {
          this.repositoryVersion = response.data.data;
          this.hasActiveReminders = response.data.data.attributes.has_active_reminders;
          this.loadRepositoryColumns();
        });
    },
    setEnforcedTableState({ enforce_table_state: enforceTableState, default_table_state: defaultTableState }) {
      this.repositoryVersion.attributes.enforce_table_state = enforceTableState;
      this.repositoryVersion.attributes.default_table_state = defaultTableState;
    },
    openManageColumnsModal() {
      const url = new URL(window.location.href);
      if (!url.searchParams.has('open_manage_columns') || !this.$refs.repositoryTable?.tableState) return;

      url.searchParams.delete('open_manage_columns');
      window.history.replaceState(window.history.state, '', url);
      document.getElementById('manage-columns')?.click();
    },
    onTableStateSaved(tableState) {
      this.openManageColumnsModal();
      if (!this.enforceTableState || !this.canEnforceTableState) return;

      axios.put(update_table_state_repository_path(this.repositoryId), {
        repository: { default_table_state: tableState }
      }).then((response) => {
        this.setEnforcedTableState(response.data);
      }).catch(() => {
        HelperModule.flashAlertMsg(this.i18n.t('general.error'), 'danger');
      });
    },
    onTableReloaded(rows) {
      this.reloadingTable = false;
      this.currentPageRows = rows;
      this.openManageColumnsModal();
    },
    importItems() {
      this.$refs.importModal.open();
    },
    clearAllReminders() {
      const rowIds = this.currentPageRows
        .filter((row) => row.active_reminders_count > 0)
        .map((row) => row.id);

      axios.post(team_repository_hide_reminders_path(this.repositoryVersion.attributes.team_id, this.repositoryId),
                 { visible_reminder_repository_row_ids: rowIds })
        .then(() => {
          this.hasActiveReminders = false;
          this.reloadingTable = true;
        })
        .catch(() => {
          HelperModule.flashAlertMsg(this.i18n.t('errors.general'), 'danger');
        });
    },
    startCreate() {
      window.repositoryItemSidebarComponent.openNewItemCard(this.repositoryId, this.addCreatedRow);
    },
    addCreatedRow(row) {
      this.$refs.repositoryTable.updateRowData(row);
      if (row.attributes.active_reminders_count > 0) this.hasActiveReminders = true;
      HelperModule.flashAlertMsg(
        this.i18n.t('repositories.create.success_flash', { record: row.attributes.name, repository: this.repositoryName }),
        'success'
      );
      this.$nextTick(() => {
        const viewport = this.$refs.repositoryTable.$refs.agGrid?.$el.querySelector('.ag-body-viewport');
        if (viewport) viewport.scrollTop = 0;
      });
    },
    changeName(name, row, callbacks = {}) {
      axios.patch(repository_repository_row_path(row.repository_id, row.id), {
        repository_row: {
          name
        }
      }).then((response) => {
        callbacks.onSuccess?.();
        this.$refs.repositoryTable.updateRowData(response.data.data);
      }).catch((error) => {
        const nameError = error.response?.data?.name?.[0];
        if (nameError && callbacks.onError) {
          callbacks.onError(nameError);
          return;
        }

        callbacks.onError?.(null);
        HelperModule.flashAlertMsg(I18n.t('general.error'), 'danger');
      });
    },
    showTextCellModal(_e, rows, colDef) {
      this.textCellModalObject = {
        row: rows[0],
        colDef
      }
    },
    openAssignToTaskModal(_e, rows) {
      this.assignToTasksModalRows = rows.map((row) => ( row.id ));
    },
    duplicateRows(_e, rows) {
      if (rows.length === 1) {
        window.repositoryItemSidebarComponent.openNewItemCard(this.repositoryId, this.addCreatedRow, rows[0].id);
        return;
      }

      const rowIds = rows.map((row) => row.id);
      axios.post(repository_copy_records_path(this.repositoryId), {
        selected_rows: rowIds
      }).then((response) => {
        this.reloadingTable = true;
        HelperModule.flashAlertMsg(response.data.flash, 'success');
      }).catch((error) => {
        HelperModule.flashAlertMsg(error.response?.data?.flash || I18n.t('general.error'), 'danger');
      });
    },
    printLabel(_e, rows) {
      this.printLabelRows = rows.map((row) => ( row.id ));
    },
    exportConsumption(_e, rows) {
      this.exportStockConsumptionRows = rows.map((row) => ( row.id ));
    },
    createEvent(_e, rows) {
      this.createEventModalRow = parseInt(rows[0].id, 10);
    },
    archiveRows(_e, rows) {
      const rowIds = rows.map((row) => row.id);
      axios.post(repository_archive_records_path(this.repositoryId), {
        selected_rows: rowIds
      }).then((response) => {
        this.reloadingTable = true;
        HelperModule.flashAlertMsg(response.data.flash, 'success');
      }).catch(() => {
        HelperModule.flashAlertMsg(I18n.t('general.error'), 'danger');
      });
    },
    restoreRows(_e, rows) {
      const rowIds = rows.map((row) => row.id);
      axios.post(repository_restore_records_path(this.repositoryId), {
        selected_rows: rowIds
      }).then((response) => {
        this.reloadingTable = true;
        HelperModule.flashAlertMsg(response.data.flash, 'success');
      }).catch((error) => {
        HelperModule.flashAlertMsg(error.response?.data?.error || I18n.t('general.error'), 'danger');
      });
    },
    async deleteRows(_e, rows) {
      const ok = await this.$refs.deleteRowsModal.show();
      if (!ok) return;

      const rowIds = rows.map((row) => row.id);
      axios.post(repository_delete_records_path(this.repositoryId), {
        selected_rows: rowIds
      }).then((response) => {
        this.reloadingTable = true;
        HelperModule.flashAlertMsg(response.data.flash, 'success');
      }).catch(() => {
        HelperModule.flashAlertMsg(I18n.t('general.error'), 'danger');
      });
    },
    exportRows(_e, rows) {
      const rowIds = rows.map((row) => row.id);

      const headerIDs = this.legacyColumnIds();

      this.exportParams = {
        rows: rowIds,
        headers: headerIDs
      }
    },
    uploadFile(row, columnDef, file) {
      const upload = new ActiveStorage.DirectUpload(file, rails_direct_uploads_path());
      upload.create((error, blob) => {
        if (error) {
          HelperModule.flashAlertMsg(`Upload failed: ${error}`, 'danger');
          // re-render the cell so it leaves the uploading state and shows the stored value again
          this.$refs.repositoryTable.gridApi?.refreshCells({ columns: [columnDef.field], force: true });
        } else {
          this.updateCell(row, columnDef, blob.signed_id);
        }
      });
    },
    updateCell(row, columnDef, value) {
      if (this.textCellModalObject?.errorMessage) {
        this.textCellModalObject = { ...this.textCellModalObject, errorMessage: null };
      }

      axios.post(repository_repository_row_repository_cell_path({
        repository_id: row.repository_id,
        repository_row_id: row.id,
        repository_column_id: columnDef.field.split('_')[1] }), {
        value: value
      }).then((response) => {
        const updatedRow = {
          id: row.id,
        }
        updatedRow[columnDef.field] = response.data.cell;
        if (response.data.active_reminders_count !== undefined) {
          updatedRow.active_reminders_count = response.data.active_reminders_count;
        }
        this.updateRowData(updatedRow);
        this.textCellModalObject = null;
      }).catch((error) => {
        const errors = error.response?.data?.errors;
        if (error.response?.data?.not_unique && this.textCellModalObject) {
          this.textCellModalObject = { ...this.textCellModalObject, errorMessage: errors[0] };
          return;
        }

        HelperModule.flashAlertMsg(errors?.length ? errors.join(' ') : I18n.t('general.error'), 'danger');
        this.textCellModalObject = null;
        // re-render the cell so it shows the stored value again
        this.$refs.repositoryTable.gridApi?.refreshCells({ columns: [columnDef.field], force: true });
      });
    },
    openStockModal(row) {
      this.stockValueModalUrl = row.stock.value.stock_url;
    },
    updateStock(row) {
      this.stockValueModalUrl = null;
      this.$refs.repositoryTable.updateRowData(row);
      if (row.attributes?.active_reminders_count > 0) this.hasActiveReminders = true;
    },
    updateRemindersCount(row, count) {
      const updatedRow = {
        id: row.id,
      }
      updatedRow['active_reminders_count'] = count;
      this.$refs.repositoryTable.updateRowData(updatedRow);
      if (count > 0) this.hasActiveReminders = true;
    },
    setUniqueItemNamesSettings(settings) {
      this.repositoryVersion.attributes.enforce_unique_item_names = settings.enforce_unique_item_names;
      this.repositoryVersion.attributes.unique_item_names_case_sensitive = settings.unique_item_names_case_sensitive;
    },
    setMandatoryColumn(field, mandatory) {
      this.mandatoryColumns = { ...this.mandatoryColumns, [field]: mandatory };
      this.$refs.repositoryTable?.gridApi?.refreshHeader();
      window.repositoryItemSidebarComponent?.reload();
    },
    legacyReloadTableComponent() {
      this.mandatoryColumns = {};
      this.repositoryColumnsDef = []
      this.loadRepositoryColumns();
    },
    toggleShowDuplicates(value) {
      if (value) {
        this.activeFilter = [];
        this.filtersResetKey += 1;
        if (this.$refs.repositoryTable) this.$refs.repositoryTable.searchValue = '';
      }
      this.showDuplicates = value;
      this.reloadingTable = true;
    },
    // Set by "Show duplicates" in the Edit column modal; removed so a reload starts with the filter off
    takeShowDuplicatesParam() {
      const url = new URL(window.location.href);
      if (!url.searchParams.has('show_duplicates')) return false;

      url.searchParams.delete('show_duplicates');
      window.history.replaceState(window.history.state, '', url);
      return true;
    },
    downloadDuplicates() {
      axios.post(export_duplicates_repository_path(this.repositoryId), {
        header_ids: this.legacyColumnIds(true),
        order: this.$refs.repositoryTable?.order
      }).then((response) => {
        HelperModule.flashAlertMsg(response.data.message, 'success');
      }).catch((error) => {
        HelperModule.flashAlertMsg(error.response?.data?.message || this.i18n.t('general.error'), 'danger');
      });
    },
    dismissDuplicatesBanner() {
      axios.post(dismiss_duplicates_banner_repository_path(this.repositoryId)).then(() => {
        this.setUniquenessConflictsCount(this.conflictsCount, true);
      }).catch(() => {
        HelperModule.flashAlertMsg(this.i18n.t('general.error'), 'danger');
      });
    },
    setUniquenessConflictsCount(count, dismissed = this.bannerDismissed) {
      this.conflictsCount = count;
      this.bannerDismissed = dismissed;
      // The banner went away (last duplicate resolved or closed), so does its filter
      if (!this.showDuplicatesBanner && this.showDuplicates) {
        this.showDuplicates = false;
        this.reloadingTable = true;
      }
    },
    applyFilters(filters) {
      this.activeFilter = filters.data
      this.reloadingTable = true
    }
  }
};
</script>
