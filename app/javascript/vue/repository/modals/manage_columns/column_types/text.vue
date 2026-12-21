<template>
  <UniqueEntriesPanel
    v-if="integrityEnabled"
    v-model:enforce="enforceUnique"
    v-model:caseSensitive="caseSensitive"
    :title="i18n.t('repositories.unique_entries.title')"
    e2eValue="enforceUniqueEntries"
  />
</template>

<script>
import UniqueEntriesPanel from '../unique_entries_panel.vue';

export default {
  name: 'TextColumnType',
  components: { UniqueEntriesPanel },
  props: {
    column: { type: Object, default: null }
  },
  data() {
    const metadata = this.column?.cellRendererParams?.metadata || {};

    return {
      integrityEnabled: !!GLOBAL_CONSTANTS.INVENTORY_INTEGRITY_ENABLED,
      enforceUnique: !!this.column?.cellRendererParams?.enforceUnique,
      caseSensitive: metadata.unique_case_sensitive !== false
    };
  },
  methods: {
    disableEnforce() {
      this.enforceUnique = false;
    },
    valid() {
      return true;
    },
    payload() {
      if (!this.integrityEnabled) return {};

      return { enforce_unique: this.enforceUnique, unique_case_sensitive: this.caseSensitive };
    }
  }
};
</script>
