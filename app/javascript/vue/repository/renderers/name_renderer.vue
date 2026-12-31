<template>
  <div class="flex items-center gap-2 relative">
    <template v-if="!editing">
      <template v-if="params.data.name">
        <div class="w-full flex relative gap-1 group">
          <a v-if="params.data.name"
            class="hover:no-underline record-info-link truncate cursor-pointer block grow"
            :title="params.data.name"
            :href="recordInfoUrl"
          >
            {{ params.data.name }}
          </a>
          <div v-if="canManage" @click="startEditing" class="tw-hidden group-hover:block">
            <i class="sn-icon sn-icon-edit cursor-pointer "></i>
          </div>
        </div>
      </template>
      <span v-else
        :title="i18n.t('my_modules.assigned_items.repository.private_repository_row_name')"
        class="text-sn-grey truncate"
      >
        <i class="sn-icon sn-icon-locked-task"></i>
        {{ i18n.t('my_modules.assigned_items.repository.private_repository_row_name', {repository_row_code: params.data.code }) }}
      </span>
      <i v-if="params.data.archived" class="sn-icon sn-icon-archived text-sn-grey" :title="i18n.t('general.archived')"></i>

      <span v-if="params.data.output" class="text-sn-grey bg-sn-light-grey text-xs px-1.5 py-1 ">
        {{ i18n.t('general.output') }}
      </span>
    </template>
    <template v-else>
      <div class="flex w-full">
        <errorFlyout :error="error" @close="errorDismissed = true" />
        <input
        type="text"
        ref="nameInput"
        class="sci-table-input-v2 grow"
        :class="{ 'error': error }"
        :placeholder="this.i18n.t('repositories.table.name.placeholder')"
        @keydown.enter="saveName"
        @keydown.escape="cancelEditing"
        @blur="saveNameClickAway"
        @keydown="handleKeydown"
        v-model="rowName" />
      </div>
    </template>

  </div>
</template>

<script>
/* global GLOBAL_CONSTANTS */

import GeneralDropdown from '../../shared/general_dropdown.vue';
import errorFlyout from './error_flyout.vue';
import fetchUniquenessError from '../uniqueness_check.js';
import {
  repository_repository_row_path
 } from '../../../routes.js';

const UNIQUENESS_CHECK_DELAY = 500;

export default {
  props: {
    params: {
      type: Object,
      required: true
    }
  },
  computed: {
    canManage() {
      return this.params?.data?.permissions?.manage || false;
    },
    recordInfoUrl() {
      return repository_repository_row_path(
        this.params.data.repository_id,
        this.params.data.id
      );
    },
    isValid() {
      return this.rowName.length > 0 && this.rowName.length <= GLOBAL_CONSTANTS.NAME_MAX_LENGTH;
    },
    uniqueError() {
      const result = this.uniqueResult;

      return result && result.value === this.rowName.trim() ? result.message : null;
    },
    error() {
      if (this.errorDismissed) return null;

      return this.validationError || this.uniqueError;
    }
  },
  components: {
    GeneralDropdown,
    errorFlyout
  },
  data() {
    return {
      editing: false,
      rowName: this.params.data.name,
      validationError: null,
      uniqueResult: null,
      errorDismissed: false,
      saving: false
    };
  },
  watch: {
    rowName() {
      this.validationError = null;
      this.errorDismissed = false;
      this.scheduleUniquenessCheck();
    }
  },
  beforeUnmount() {
    this.stopUniquenessCheck();
  },
  methods: {
    startEditing() {
      if (this.editing) return;
      this.rowName = this.params.data.name;
      this.editing = true;
      this.$nextTick(() => {
        this.$refs.nameInput.focus();
      });
    },
    saveNameClickAway() {
      if (this.editing) {
        this.saveName();
      }
    },
    cancelEditing() {
      this.stopUniquenessCheck();
      this.editing = false;
      this.rowName = this.params.data.name;
      this.validationError = null;
      this.uniqueResult = null;
    },
    stopUniquenessCheck() {
      clearTimeout(this.uniquenessTimer);
      this.uniquenessRequest = null;
    },
    scheduleUniquenessCheck() {
      this.stopUniquenessCheck();

      const value = this.rowName.trim();
      const enforceUniqueNames = this.params.colDef?.cellRendererParams?.enforceUniqueNames?.();
      if (!this.editing || !enforceUniqueNames) return;
      if (value === '' || value.length > GLOBAL_CONSTANTS.NAME_MAX_LENGTH) return;
      if (value === this.params.data.name || this.uniqueResult?.value === value) return;

      this.uniquenessTimer = setTimeout(async () => {
        const request = fetchUniquenessError(this.params.data.repository_id, 'name', value, this.params.data.id);
        this.uniquenessRequest = request;
        const message = await request;
        if (this.uniquenessRequest !== request) return;

        this.uniqueResult = { value, message };
      }, UNIQUENESS_CHECK_DELAY);
    },
    handleKeydown(event) {
      // Prevent arrow keys from moving the table selection
      if (event.key === 'ArrowLeft') {
        event.stopPropagation();
        this.$refs.nameInput.selectionStart -= 1;
      } else if (event.key === 'ArrowRight') {
        event.stopPropagation();
        this.$refs.nameInput.selectionEnd += 1;
      } else if (event.key === 'Home') {
        event.stopPropagation();
        this.$refs.nameInput.selectionStart = 0;
      } else if (event.key === 'End') {
        event.stopPropagation();
        this.$refs.nameInput.selectionEnd = this.rowName.length;
      } else if ((event.key === 'a' || event.key === 'A') && (event.ctrlKey || event.metaKey)) {
        event.stopPropagation();
      }
    },
    saveName() {
      this.errorDismissed = false;
      if (!this.isValid) {
        if (this.rowName.length == 0) {
          this.validationError = this.i18n.t('repositories.table.name.errors.is_empty');
        } else if (this.rowName.length > GLOBAL_CONSTANTS.NAME_MAX_LENGTH) {
          this.validationError = this.i18n.t('repositories.table.name.errors.too_long', { max_length: GLOBAL_CONSTANTS.NAME_MAX_LENGTH });
        }
        return;
      }
      if (this.uniqueError) return;

      this.stopUniquenessCheck();
      this.editing = false;

      if (this.rowName == this.params.data.name) return;

      if (this.saving) return;

      this.saving = true;

      const submittedName = this.rowName;
      this.params.dtComponent.$emit('changeName', submittedName, this.params.data, {
        onSuccess: () => {
          this.saving = false;
        },
        onError: (message) => {
          this.saving = false;
          if (!message) return;

          this.uniqueResult = { value: submittedName.trim(), message };
          this.rowName = submittedName;
          this.editing = true;
          this.$nextTick(() => {
            this.$refs.nameInput?.focus();
          });
        }
      });
    }
  }
};
</script>
