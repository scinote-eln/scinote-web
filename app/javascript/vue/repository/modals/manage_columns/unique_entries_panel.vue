<template>
  <div class="flex flex-col gap-4 p-4 mt-6 rounded bg-sn-super-light-grey" :data-e2e="`e2e-CT-invItems-manageColumns-${e2eValue}`">
    <div class="flex items-center gap-4">
      <div class="grow font-bold">{{ title }}</div>
      <span class="sci-toggle-checkbox-container shrink-0">
        <input type="checkbox"
               class="sci-toggle-checkbox"
               :checked="enforce"
               :disabled="duplicatesStatus === 'checking'"
               @change="changeEnforce($event.target.checked)"
               :data-e2e="`e2e-TG-invItems-manageColumns-${e2eValue}`" />
        <span class="sci-toggle-checkbox-label"></span>
      </span>
    </div>
    <div v-if="duplicatesStatus === 'checking'"
         class="flex items-start gap-3 p-4 rounded bg-sn-background-brittlebush"
         :data-e2e="`e2e-AL-invItems-manageColumns-${e2eValue}-checking`">
      <div class="sci-loader shrink-0 !m-0 !w-6 !h-6 bg-contain"></div>
      <div>
        <div class="font-bold">{{ i18n.t('repositories.unique_entries.checking_title') }}</div>
        <div>{{ i18n.t('repositories.unique_entries.checking_description') }}</div>
      </div>
    </div>
    <div v-else-if="duplicatesStatus === 'found'"
         class="flex items-start gap-3 p-4 rounded bg-sn-background-passion"
         :data-e2e="`e2e-AL-invItems-manageColumns-${e2eValue}-duplicatesFound`">
      <i class="sn-icon sn-icon-alert-destructive text-sn-alert-passion"></i>
      <div class="flex flex-col gap-1">
        <div class="font-bold">{{ i18n.t('repositories.unique_entries.duplicates_found_title') }}</div>
        <div>{{ i18n.t('repositories.unique_entries.duplicates_found_description') }}</div>
        <div class="flex items-center gap-2 mt-2">
          <button type="button" class="btn btn-secondary btn-sm" @click="$emit('showDuplicates')"
                  :data-e2e="`e2e-BT-invItems-manageColumns-${e2eValue}-showDuplicates`">
            {{ i18n.t('repositories.unique_entries.show_duplicates') }}
          </button>
          <button type="button" class="btn btn-secondary btn-sm" @click="$emit('downloadDuplicates')"
                  :data-e2e="`e2e-BT-invItems-manageColumns-${e2eValue}-downloadDuplicates`">
            <i class="sn-icon sn-icon-export"></i>
            {{ i18n.t('repositories.unique_entries.download_duplicates') }}
          </button>
        </div>
      </div>
    </div>
    <template v-else-if="enforce">
      <label v-for="option in caseOptions" :key="option.value"
             class="flex items-center gap-3 mb-0 font-normal cursor-pointer">
        <span class="sci-radio-container">
          <input type="radio"
                 class="sci-radio"
                 :name="`${e2eValue}-case-sensitive`"
                 :value="option.value"
                 :checked="caseSensitive === option.value"
                 @change="changeCaseSensitive(option.value)"
                 :data-e2e="`e2e-RB-invItems-manageColumns-${e2eValue}-${option.e2e}`" />
          <span class="sci-radio-label"></span>
        </span>
        {{ option.label }}
      </label>
    </template>
  </div>
</template>

<script>
// Toggle for enforcing unique values with a case sensitivity choice (used by the Name and Text columns)
export default {
  name: 'UniqueEntriesPanel',
  props: {
    title: { type: String, required: true },
    enforce: { type: Boolean, default: false },
    caseSensitive: { type: Boolean, default: true },
    e2eValue: { type: String, default: 'uniqueEntries' },
    // null, 'checking' or 'found'
    duplicatesStatus: { type: String, default: null }
  },
  emits: ['update:enforce', 'update:caseSensitive', 'uniquenessChanged', 'showDuplicates', 'downloadDuplicates'],
  computed: {
    caseOptions() {
      return [
        { value: true, label: this.i18n.t('repositories.unique_entries.case_sensitive'), e2e: 'caseSensitive' },
        { value: false, label: this.i18n.t('repositories.unique_entries.case_insensitive'), e2e: 'caseInsensitive' }
      ];
    }
  },
  methods: {
    changeEnforce(value) {
      this.$emit('update:enforce', value);
      this.$emit('uniquenessChanged');
    },
    changeCaseSensitive(value) {
      this.$emit('update:caseSensitive', value);
      this.$emit('uniquenessChanged');
    }
  }
};
</script>
