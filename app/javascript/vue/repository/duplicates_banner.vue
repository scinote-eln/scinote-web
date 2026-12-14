<template>
  <div class="flex items-center gap-3 min-w-0 rounded-lg bg-sn-background-passion py-2 pl-4 pr-2 text-sn-black"
       data-e2e="e2e-AL-invInventory-duplicates">
    <i class="sn-icon sn-icon-alert-destructive text-sn-alert-passion shrink-0"></i>
    <span class="max-xl:hidden min-w-0 leading-5"
          v-html="i18n.t('repositories.duplicates_banner.message_html', { count: count })"></span>
    <span class="xl:hidden whitespace-nowrap leading-5"
          v-html="i18n.t('repositories.duplicates_banner.short_message_html', { count: count })"></span>
    <label :for="checkboxId"
           class="flex items-center gap-2 shrink-0 whitespace-nowrap h-9 mb-0 rounded-lg bg-sn-white px-3 font-normal leading-5 cursor-pointer">
      <span class="sci-checkbox-container">
        <input
          :id="checkboxId"
          type="checkbox"
          class="sci-checkbox"
          :checked="modelValue"
          :disabled="disabled"
          data-e2e="e2e-CB-invInventory-showDuplicates"
          @change="$emit('update:modelValue', $event.target.checked)"
        />
        <span class="sci-checkbox-label"></span>
      </span>
      {{ i18n.t('repositories.duplicates_banner.show_duplicates') }}
    </label>
    <button type="button"
            class="flex items-center gap-2 shrink-0 whitespace-nowrap h-9 rounded-lg border-0 bg-sn-white px-3 leading-5"
            :title="i18n.t('repositories.duplicates_banner.download_duplicates')"
            data-e2e="e2e-BT-invInventory-downloadDuplicates"
            @click="$emit('download')">
      <i class="sn-icon sn-icon-export"></i>
      <span class="max-xl:hidden">{{ i18n.t('repositories.duplicates_banner.download_duplicates') }}</span>
    </button>
    <button type="button"
            class="btn btn-light btn-black icon-btn !bg-transparent shrink-0"
            :title="i18n.t('general.close')"
            data-e2e="e2e-BT-invInventory-closeDuplicates"
            @click="$emit('close')">
      <i class="sn-icon sn-icon-close"></i>
    </button>
  </div>
</template>

<script>
export default {
  name: 'DuplicatesBanner',
  props: {
    count: { type: Number, required: true },
    modelValue: { type: Boolean, default: false },
    disabled: { type: Boolean, default: false },
    repositoryId: { type: Number, required: true }
  },
  emits: ['update:modelValue', 'download', 'close'],
  computed: {
    checkboxId() {
      return `show-duplicates-${this.repositoryId}`;
    }
  }
};
</script>
