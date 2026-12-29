<template>
  <div ref="modal" class="modal" tabindex="-1" role="dialog">
    <div class="modal-dialog" role="document">
      <div class="modal-content" data-e2e="e2e-MD-invItems-addText">
        <div class="modal-header">
          <button type="button" class="close" data-dismiss="modal" aria-label="Close" data-e2e="e2e-BT-invItems-addTextModal-close">
            <i class="sn-icon sn-icon-close"></i>
          </button>
          <h4
            class="modal-title truncate !block"
            id="edit-project-modal-label"
            :title="colDef.headerName"
            data-e2e="e2e-TX-invItems-addTextModal-title"
          >
            {{ colDef.headerName }}
          </h4>
        </div>
        <div class="modal-body">
          <div v-if="editMode"
               class="sci-input-container-v2 !h-40"
               :class="{ error: fieldError }"
               :data-error="fieldError">
            <textarea
              v-model="textValue"
              ref="input"
              @blur="touched = true"
              class="sci-input-field w-full "
              data-e2e="e2e-TX-invItems-addTextModal-textArea"
            ></textarea>
          </div>
          <div v-else class="[&_.atwho-user-container]:!whitespace-normal whitespace-pre-wrap break-words">
            <span data-e2e="e2e-TX-invItems-addTextModal-textArea"><TextWithLinks :text="textValue" /></span>
          </div>
        </div>
        <div class="modal-footer">
          <button
            v-if="editMode"
            type="button"
            class="btn btn-secondary"
            @click="cancelEdit"
            data-e2e="e2e-BT-invItems-addTextModal-cancel"
          >{{ i18n.t('general.cancel') }}</button>
          <button
            v-else
            type="button"
            class="btn btn-secondary"
            data-dismiss="modal"
            data-e2e="e2e-BT-invItems-addTextModal-cancel"
          >{{ i18n.t('general.close') }}</button>
          <button
            v-if="canManage && !editMode"
            type="button"
            class="btn btn-primary"
            @click="startEdit"
            data-e2e="e2e-BT-invItems-addTextModal-edit"
          >{{ i18n.t('general.edit') }}</button>
          <button
            v-if="editMode"
            type="button"
            class="btn btn-primary"
            @click="saveCell"
            data-e2e="e2e-BT-invItems-addTextModal-save"
          >{{ i18n.t('general.save') }}</button>
        </div>
      </div>
    </div>
  </div>
</template>

<script>
/* global GLOBAL_CONSTANTS */

import modalMixin from '../../shared/modal_mixin';
import TextWithLinks from '../../shared/text_with_links.vue';

const UNIQUENESS_CHECK_DELAY = 500;

export default {
  name: 'TextCellModal',
  components: {
    TextWithLinks
  },
  props: {
    colDef: Object,
    row: Object,
    errorMessage: { type: String, default: null },
    uniquenessCheck: { type: Function, default: null }
  },
  data: () => ({
    textValue: '',
    touched: false,
    rejectedValue: null,
    originalValue: '',
    editMode: false,
    liveUniqueResult: null
  }),
  watch: {
    errorMessage(newVal) {
      this.rejectedValue = newVal ? this.textValue.trim().toLowerCase() : null;
    },
    textValue() {
      this.scheduleUniquenessCheck();
    }
  },
  computed: {
    canManage() {
      return this.row.permissions?.manage || false;
    },
    mandatory() {
      const { isMandatory, mandatory } = this.colDef.cellRendererParams || {};

      return isMandatory ? !!isMandatory() : !!mandatory;
    },
    isEmpty() {
      return this.textValue.trim() === '';
    },
    showError() {
      return this.mandatory && this.touched && this.isEmpty;
    },
    showUniqueError() {
      return !!this.errorMessage && this.rejectedValue !== null
        && this.textValue.trim().toLowerCase() === this.rejectedValue;
    },
    liveUniqueError() {
      const result = this.liveUniqueResult;

      return result && result.value === this.textValue.trim() ? result.message : null;
    },
    fieldError() {
      if (this.showError) return this.i18n.t('repositories.mandatory_column.field_error');
      if (this.showUniqueError) return this.errorMessage;
      if (this.liveUniqueError) return this.liveUniqueError;

      return null;
    }
  },
  created() {
    this.originalValue = this.row[this.colDef.field]?.value?.edit || '';
    this.textValue = this.originalValue;
    this.editMode = this.canManage && this.originalValue === '';
  },
  mounted() {
    this.$nextTick(this.initContent);
  },
  beforeUnmount() {
    clearTimeout(this.uniquenessTimer);
    this.uniquenessRequest = null;
  },
  mixins: [modalMixin],
  methods: {
    initContent() {
      if (this.$refs.input) {
        SmartAnnotation.init($(this.$refs.input), false);
        this.$refs.input.focus();
      }
    },
    scheduleUniquenessCheck() {
      clearTimeout(this.uniquenessTimer);
      this.uniquenessRequest = null;

      const value = this.textValue.trim();
      if (!this.uniquenessCheck || !this.editMode || value === '' || value.length > GLOBAL_CONSTANTS.TEXT_MAX_LENGTH) return;
      if (this.liveUniqueResult?.value === value) return;

      this.uniquenessTimer = setTimeout(async () => {
        const request = this.uniquenessCheck(value);
        this.uniquenessRequest = request;
        const message = await request;
        if (this.uniquenessRequest !== request) return;

        this.liveUniqueResult = { value, message };
      }, UNIQUENESS_CHECK_DELAY);
    },
    startEdit() {
      this.editMode = true;
      this.$nextTick(this.initContent);
    },
    cancelEdit() {
      if (this.originalValue === '') {
        this.close();
        return;
      }

      this.textValue = this.originalValue;
      this.editMode = false;
      this.$nextTick(this.initContent);
    },
    saveCell() {
      this.textValue = this.$refs.input.value;
      this.touched = true;
      if (this.showError && this.row.id) return;
      if (this.showUniqueError || this.liveUniqueError) return;

      this.$emit(
        'updateCell',
        this.row,
        this.colDef,
        this.$refs.input.value
      );
    }
  }
};
</script>
