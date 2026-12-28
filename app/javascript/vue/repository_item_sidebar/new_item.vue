<template>
  <div class="w-full h-full pl-6 bg-white flex flex-col" data-e2e="e2e-CO-itemCard-create">
    <div class="flex flex-col pt-6">
      <div class="flex items-center gap-4 h-[30px] pr-6">
        <div class="relative flex-1 text-xl font-semibold">
          <input
            ref="nameInput"
            v-model="name"
            type="text"
            class="w-full leading-5 outline-none pl-0 border-0 border-solid border-y border-t-transparent placeholder:text-sn-grey placeholder:font-normal"
            :class="nameError ? 'border-b-sn-delete-red' : 'border-b-transparent focus:border-b-sn-science-blue'"
            :placeholder="i18n.t('repositories.item_card.new_item.title_placeholder')"
            data-e2e="e2e-IF-itemCard-title"
            @blur="onNameBlur"/>
          <div v-if="nameError" class="absolute -bottom-4 w-full truncate text-xs font-normal text-sn-delete-red"
            data-e2e="e2e-TX-itemCard-titleError">
            {{ nameError }}
          </div>
        </div>
        <i class="sn-icon sn-icon-close cursor-pointer" data-e2e="e2e-BT-itemCard-close" @click="$emit('close')"></i>
      </div>
      <div class="bg-sn-light-grey h-px mt-5 mr-6"></div>
    </div>

    <div id="body-wrapper" class="flex-1 min-h-0 overflow-y-auto overflow-x-hidden pt-6">
      <div v-if="loading" key="loading" class="h-full flex">
        <div class="sci-loader"></div>
      </div>
      <div v-else id="scrollSpyContent" :key="formKey" class="flex justify-between">
        <div class="flex flex-col gap-6 w-[350px]">
          <template v-for="(section, index) in sections" :key="section.sectionId">
            <div v-if="index > 0" class="bg-sn-light-grey h-px"></div>
            <section :id="section.sectionId" class="flex flex-col min-h-[64px]">
              <div :id="section.label" class="font-inter text-lg font-semibold leading-7 mb-6 transition-colors duration-300">
                {{ i18n.t(`repositories.highlight_component.${section.labelAlias}`) }}
              </div>
              <div v-if="section.columns.length" class="flex flex-col gap-4">
                <template v-for="(column, columnIndex) in section.columns" :key="column.id">
                  <div v-if="columnIndex > 0" class="sci-divider"></div>
                  <div class="font-semibold">
                    {{ column.name }}<span v-if="column.mandatory" class="text-sn-alert-passion">*</span>
                  </div>
                  <NewItemCell
                    :column="column"
                    :repositoryId="repositoryId"
                    :itemName="name"
                    :canManageStock="canManageStock"
                    :initialCell="rowToDuplicate?.cells[column.id]"
                    :initialStock="rowToDuplicate?.stock?.column_id === column.id ? rowToDuplicate.stock.draft : null"
                    :showErrors="!!rowToDuplicate"
                    :invalid="!!cellErrors[column.id]"
                    :checkUniqueness="uniqueColumnIds.includes(column.id) ? (value) => fetchUniqueError(column.id, value) : null"
                    @change="onCellChange(column.id, $event)"/>
                  <div v-if="cellErrors[column.id]"
                       class="-mt-3 text-xs text-sn-delete-red"
                       data-e2e="e2e-TX-itemCard-cellUniqueError">
                    {{ cellErrors[column.id] }}
                  </div>
                </template>
              </div>
              <div v-else class="text-sn-dark-grey text-sm leading-5">
                {{ i18n.t('repositories.item_card.no_custom_columns_label') }}
              </div>
            </section>
          </template>
        </div>
        <div class="min-w-[130px] h-fit sticky top-0 pr-6">
          <ScrollSpy :itemsToCreate="sections"/>
        </div>
      </div>
    </div>

    <div class="pr-6">
      <div class="bg-sn-light-grey h-px"></div>
      <div class="flex items-center justify-between h-[76px]">
        <div class="flex items-center gap-6">
          <label v-if="myModuleId" class="flex items-center gap-2 mb-0 font-normal cursor-pointer">
            <span class="sci-checkbox-container">
              <input v-model="markAsOutput" type="checkbox" class="sci-checkbox" data-e2e="e2e-CB-itemCard-markAsOutput"/>
              <span class="sci-checkbox-label"></span>
            </span>
            {{ i18n.t('repositories.item_card.new_item.mark_as_output') }}
          </label>
          <label class="flex items-center gap-2 mb-0 font-normal cursor-pointer">
            <span class="sci-checkbox-container">
              <input v-model="createAnother" type="checkbox" class="sci-checkbox" data-e2e="e2e-CB-itemCard-createAnother"/>
              <span class="sci-checkbox-label"></span>
            </span>
            {{ i18n.t('repositories.item_card.new_item.create_another') }}
          </label>
        </div>
        <div :data-sn-tooltip="disabledReason" data-e2e="e2e-CO-itemCard-createItemWrapper">
          <button type="button" class="btn btn-primary" :disabled="!canCreate" data-e2e="e2e-BT-itemCard-createItem"
            @click="createItem">
            {{ i18n.t(`repositories.item_card.new_item.${creating ? 'creating' : 'create_item'}`) }}
          </button>
        </div>
      </div>
    </div>

    <Teleport to="body">
      <ConfirmationModal
        ref="discardModal"
        :title="i18n.t('repositories.item_card.new_item.discard_title')"
        :description="i18n.t('repositories.item_card.new_item.discard_description')"
        :cancelText="i18n.t('repositories.item_card.new_item.discard_cancel')"
        :confirmText="i18n.t('repositories.item_card.new_item.discard_confirm')"
        confirmClass="btn btn-danger"
        e2eValue="itemCard-discardNewItem"/>
    </Teleport>
  </div>
</template>

<script>
/* global ActiveStorage GLOBAL_CONSTANTS HelperModule I18n */

import axios from '../../packs/custom_axios.js';
import ConfirmationModal from '../shared/confirmation_modal.vue';
import ScrollSpy from './scroll_spy.vue';
import NewItemCell from './new_item_cell.vue';
import tooltipMixin from '../mixins/tooltipMixin.js';
import {
  duplicate_repository_repository_row_path,
  new_repository_repository_row_path,
  repository_repository_rows_path,
  rails_direct_uploads_path,
  check_uniqueness_repository_repository_rows_path
} from '../../routes.js';

const UNIQUENESS_CHECK_DELAY = 500;
const NAME_KEY = 'name';

const MANDATORY_SECTION = {
  id: 'highlight-item-mandatory',
  textId: 'text-item-mandatory',
  labelAlias: 'mandatory_columns_label',
  label: 'mandatory-columns-label',
  sectionId: 'mandatory-columns-section'
};
const CUSTOM_SECTION = {
  id: 'highlight-item-custom',
  textId: 'text-item-custom',
  labelAlias: 'custom_columns_label',
  label: 'custom-columns-label',
  sectionId: 'custom-columns-section'
};

const isBlank = (value) => {
  if (value === null || value === undefined) return true;
  if (typeof value === 'string') return value.trim() === '';
  if (Array.isArray(value)) return value.length === 0;
  if (value.constructor === Object) return Object.values(value).every(isBlank);

  return false;
};

const directUpload = (file) => new Promise((resolve, reject) => {
  new ActiveStorage.DirectUpload(file, rails_direct_uploads_path()).create((error, blob) => {
    if (error) {
      reject(error);
    } else {
      resolve(blob.signed_id);
    }
  });
});

export default {
  name: 'NewItem',
  components: {
    ConfirmationModal,
    ScrollSpy,
    NewItemCell
  },
  mixins: [tooltipMixin],
  props: {
    repositoryId: { type: [Number, String], required: true },
    rowToDuplicateId: { type: [Number, String], default: null },
    myModuleId: { type: [Number, String], default: null },
    initialName: { type: String, default: '' },
    initialMarkAsOutput: { type: Boolean, default: false }
  },
  emits: ['created', 'close'],
  data() {
    return {
      loading: true,
      columns: [],
      canManageStock: false,
      uniqueItemNames: false,
      name: this.initialName,
      nameTouched: !!this.initialName,
      markAsOutput: this.initialMarkAsOutput,
      uniqueResults: {},
      pendingChecks: {},
      serverCellErrors: {},
      cells: {},
      rowToDuplicate: null,
      createAnother: false,
      creating: false,
      formKey: 0,
      discardConfirmation: null
    };
  },
  computed: {
    nameError() {
      const name = this.name.trim();
      const attribute = this.i18n.t('repositories.item_card.header_title');

      if (!name && this.nameTouched) {
        return this.i18n.t('inline_edit.errors.blank', { attribute });
      }
      if (name.length > GLOBAL_CONSTANTS.NAME_MAX_LENGTH) {
        return this.i18n.t('inline_edit.errors.over_limit', { attribute, limit: GLOBAL_CONSTANTS.NAME_MAX_LENGTH });
      }
      return this.uniqueError(NAME_KEY);
    },
    uniqueColumnIds() {
      return this.columns
        .filter((column) => column.data_type === 'RepositoryTextValue' && column.metadata?.enforce_unique === true)
        .map((column) => column.id);
    },
    cellErrors() {
      const errors = {};
      this.columns.forEach((column) => {
        const error = this.serverCellErrors[column.id] || this.cellLimitError(column) || this.uniqueError(column.id);
        if (error) errors[column.id] = error;
      });
      return errors;
    },
    isChecking() {
      return Object.keys(this.pendingChecks).length > 0;
    },
    sections() {
      const mandatory = this.columns.filter((column) => column.mandatory);
      const custom = this.columns.filter((column) => !column.mandatory);
      const sections = [];

      if (mandatory.length) sections.push({ ...MANDATORY_SECTION, columns: mandatory });
      if (custom.length || !mandatory.length) sections.push({ ...CUSTOM_SECTION, columns: custom });

      return sections;
    },
    filledCells() {
      return Object.fromEntries(Object.entries(this.cells).filter(([, value]) => !isBlank(value)));
    },
    copiedColumnIds() {
      if (!this.rowToDuplicate) return [];

      return Object.keys(this.rowToDuplicate.cells).filter((columnId) => !(columnId in this.cells));
    },
    isDirty() {
      return this.name.trim() !== '' || Object.keys(this.filledCells).length > 0 || this.copiedColumnIds.length > 0;
    },
    disabledReason() {
      if (this.canCreate || this.loading || this.creating) return null;

      const scope = 'repositories.item_card.new_item.disabled_reasons';
      if (this.name.trim() === '') return this.i18n.t(`${scope}.name_missing`);
      if (this.nameError) return this.nameError;
      if (Object.keys(this.cellErrors).length > 0) return this.i18n.t(`${scope}.invalid_values`);
      if (this.isChecking) return this.i18n.t(`${scope}.checking`);

      return this.i18n.t(`${scope}.mandatory_missing`);
    },
    canCreate() {
      return !this.loading && !this.creating && !this.isChecking && this.name.trim() !== '' && !this.nameError
        && Object.keys(this.cellErrors).length === 0
        && this.columns.every((column) => !column.mandatory || this.isFilled(column.id));
    }
  },
  watch: {
    name() {
      this.scheduleNameCheck();
    }
  },
  beforeUnmount() {
    this.cancelChecks();
  },
  created() {
    this.checkTimers = {};
    this.checkRequestIds = {};
    this.lastCheckRequestId = 0;

    const query = this.rowToDuplicateId ? { row_to_duplicate_id: this.rowToDuplicateId } : {};
    axios.get(new_repository_repository_row_path(this.repositoryId, query))
      .then(({ data }) => {
        this.columns = data.column_defs;
        this.canManageStock = data.can_manage_stock;
        this.uniqueItemNames = data.unique_item_names;
        if (data.row_to_duplicate) {
          this.prefill(data.row_to_duplicate);
        } else if (this.name.trim()) {
          this.scheduleNameCheck({ immediate: true });
        }
        this.loading = false;
      })
      .catch(() => {
        HelperModule.flashAlertMsg(I18n.t('general.error'), 'danger');
        this.$emit('close');
      });
  },
  mounted() {
    this.focusName();
  },
  methods: {
    prefill(rowToDuplicate) {
      this.rowToDuplicate = { ...rowToDuplicate, id: this.rowToDuplicateId };
      this.name = rowToDuplicate.name;
      this.nameTouched = true;
      if (rowToDuplicate.stock) this.cells[rowToDuplicate.stock.column_id] = rowToDuplicate.stock.draft;
      this.setUniqueResults(rowToDuplicate.errors, { name: true, columnIds: this.uniqueColumnIds });
    },
    fieldValue(key) {
      if (key === NAME_KEY) return this.name.trim();

      const value = key in this.cells ? this.cells[key] : this.rowToDuplicate?.cells[key]?.value?.edit;
      return typeof value === 'string' ? value.trim() : '';
    },
    uniqueError(key) {
      const result = this.uniqueResults[key];

      return result && result.value === this.fieldValue(key) ? result.message : null;
    },
    cellLimitError(column) {
      if (column.data_type !== 'RepositoryTextValue') return null;
      if (this.fieldValue(column.id).length <= GLOBAL_CONSTANTS.TEXT_MAX_LENGTH) return null;

      return this.i18n.t('inline_edit.errors.over_limit', { attribute: column.name, limit: GLOBAL_CONSTANTS.TEXT_MAX_LENGTH });
    },
    setUniqueResults(errors, { name = false, columnIds = [] }) {
      const results = { ...this.uniqueResults };
      if (name) results[NAME_KEY] = { value: this.fieldValue(NAME_KEY), message: errors.name?.[0] || null };
      columnIds.forEach((columnId) => {
        results[columnId] = { value: this.fieldValue(columnId), message: errors.unique_cells?.[columnId]?.[0] || null };
      });
      this.uniqueResults = results;
    },
    async fetchUniqueError(key, value) {
      const params = key === NAME_KEY ? { name: value } : { repository_cells: { [key]: value } };
      try {
        const { data } = await axios.post(check_uniqueness_repository_repository_rows_path(this.repositoryId), params);
        return (key === NAME_KEY ? data.name?.[0] : data.unique_cells?.[key]?.[0]) || null;
      } catch {
        return null;
      }
    },
    scheduleNameCheck({ immediate = false } = {}) {
      const value = this.fieldValue(NAME_KEY);
      const checkable = this.uniqueItemNames && value !== '' && value.length <= GLOBAL_CONSTANTS.NAME_MAX_LENGTH;
      this.scheduleCheck(NAME_KEY, checkable, immediate);
    },
    scheduleCellCheck(columnId) {
      const value = this.fieldValue(columnId);
      const checkable = this.uniqueColumnIds.includes(columnId) && value !== ''
        && value.length <= GLOBAL_CONSTANTS.TEXT_MAX_LENGTH;
      this.scheduleCheck(columnId, checkable, true);
    },
    scheduleCheck(key, checkable, immediate) {
      clearTimeout(this.checkTimers[key]);
      delete this.checkTimers[key];
      delete this.checkRequestIds[key];

      const value = this.fieldValue(key);
      if (!checkable || this.uniqueResults[key]?.value === value) {
        this.setPending(key, false);
        return;
      }

      this.setPending(key, true);
      if (immediate) {
        this.runCheck(key, value);
      } else {
        this.checkTimers[key] = setTimeout(() => this.runCheck(key, value), UNIQUENESS_CHECK_DELAY);
      }
    },
    async runCheck(key, value) {
      delete this.checkTimers[key];
      this.lastCheckRequestId += 1;
      const requestId = this.lastCheckRequestId;
      this.checkRequestIds[key] = requestId;

      const message = await this.fetchUniqueError(key, value);
      if (this.checkRequestIds[key] !== requestId) return;

      delete this.checkRequestIds[key];
      this.uniqueResults = { ...this.uniqueResults, [key]: { value, message } };
      this.setPending(key, false);
    },
    setPending(key, pending) {
      if (!!this.pendingChecks[key] === pending) return;

      const { [key]: _removed, ...rest } = this.pendingChecks;
      this.pendingChecks = pending ? { ...rest, [key]: true } : rest;
    },
    cancelChecks() {
      Object.values(this.checkTimers).forEach(clearTimeout);
      this.checkTimers = {};
      this.checkRequestIds = {};
      this.pendingChecks = {};
    },
    onNameBlur() {
      this.nameTouched = true;
      if (this.checkTimers[NAME_KEY]) this.scheduleNameCheck({ immediate: true });
    },
    isFilled(columnId) {
      return columnId in this.filledCells || this.copiedColumnIds.includes(String(columnId));
    },
    focusName() {
      this.$refs.nameInput.focus({ preventScroll: true });
    },
    confirmDiscard() {
      if (this.creating) return Promise.resolve(false);
      if (!this.isDirty) return Promise.resolve(true);

      if (!this.discardConfirmation) {
        this.discardConfirmation = this.$refs.discardModal.show().finally(() => {
          this.discardConfirmation = null;
        });
      }
      return this.discardConfirmation;
    },
    async createItem() {
      this.creating = true;
      const row = await this.postItem().catch((error) => {
        const errors = error.response?.data || {};
        const uniqueCells = errors.unique_cells || {};
        const missingCells = errors.repository_cells || {};
        if (errors.name || Object.keys(uniqueCells).length || Object.keys(missingCells).length) {
          this.setUniqueResults(errors, { name: !!errors.name, columnIds: Object.keys(uniqueCells) });
          this.serverCellErrors = Object.fromEntries(
            Object.entries(missingCells).map(([columnId, messages]) => [columnId, messages[0]])
          );
          return;
        }

        HelperModule.flashAlertMsg(I18n.t('general.error'), 'danger');
      });
      this.creating = false;
      if (!row) return;

      this.$emit('created', row);
      this.reset();
      if (this.createAnother) {
        this.focusName();
      } else {
        this.$emit('close');
      }
    },
    async postItem() {
      const repositoryCells = {};
      const cells = this.rowToDuplicate ? this.cells : this.filledCells;
      await Promise.all(Object.entries(cells).map(async ([columnId, value]) => {
        if (isBlank(value)) {
          repositoryCells[columnId] = null;
        } else {
          repositoryCells[columnId] = value instanceof File ? await directUpload(value) : value;
        }
      }));

      const url = this.rowToDuplicate
        ? duplicate_repository_repository_row_path(this.repositoryId, this.rowToDuplicate.id)
        : repository_repository_rows_path(this.repositoryId);
      const taskParams = this.myModuleId ? { my_module_id: this.myModuleId, is_output: this.markAsOutput } : {};
      const response = await axios.post(url, {
        repository_row: { name: this.name.trim() },
        repository_cells: repositoryCells,
        ...taskParams
      });
      return response.data.data;
    },
    onCellChange(columnId, value) {
      this.cells[columnId] = value;
      if (this.serverCellErrors[columnId]) {
        const { [columnId]: _removed, ...rest } = this.serverCellErrors;
        this.serverCellErrors = rest;
      }
      this.scheduleCellCheck(columnId);
    },
    reset() {
      this.cancelChecks();
      this.uniqueResults = {};
      this.serverCellErrors = {};
      this.rowToDuplicate = null;
      this.name = '';
      this.nameTouched = false;
      this.markAsOutput = false;
      this.cells = {};
      this.formKey += 1;
    }
  }
};
</script>
