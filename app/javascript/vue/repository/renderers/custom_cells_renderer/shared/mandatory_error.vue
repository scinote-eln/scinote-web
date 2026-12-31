<template>
  <div v-if="show && inline"
    class="absolute top-full left-0 w-full truncate text-xs text-sn-delete-red"
    data-e2e="e2e-TX-itemCard-mandatoryError">
    {{ message }}
  </div>
  <div v-else-if="show && !dismissed"
    class="absolute top-0 left-0 w-0 pointer-events-none"
    data-e2e="e2e-TX-invItems-mandatoryError">
    <ErrorFlyout :error="message" @close="dismissed = true" />
  </div>
</template>

<script>
import ErrorFlyout from '../../error_flyout.vue';

export default {
  name: 'MandatoryError',
  components: {
    ErrorFlyout
  },
  props: {
    show: { type: Boolean, default: false },
    inline: { type: Boolean, default: true }
  },
  data() {
    return {
      dismissed: false
    };
  },
  computed: {
    message() {
      return this.i18n.t('repositories.mandatory_column.field_error');
    }
  },
  watch: {
    show(value) {
      if (!value) this.dismissed = false;
    }
  }
};
</script>
