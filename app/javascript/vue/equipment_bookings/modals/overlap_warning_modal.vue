<template>
  <div ref="modal" class="modal" tabindex="-1" role="dialog" @keydown.esc.stop="close">
    <div class="modal-dialog" role="document" data-e2e="e2e-MD-equipmentBooking-overlapWarning">
      <div class="modal-content">
        <div class="modal-header">
          <button
            type="button"
            class="close"
            aria-label="Close"
            @click="close"
            data-e2e="e2e-BT-equipmentBooking-overlapWarning-close"
          >
            <i class="sn-icon sn-icon-close"></i>
          </button>
          <h4 class="modal-title truncate !block" data-e2e="e2e-TX-equipmentBooking-overlapWarning-title">
            {{ i18n.t('equipment_bookings.index.overlap_warning_modal.title') }}
          </h4>
        </div>
        <div class="modal-body">
          <p class="mb-4" data-e2e="e2e-TX-equipmentBooking-overlapWarning-description">
            {{ i18n.t('equipment_bookings.index.overlap_warning_modal.description') }}
          </p>
          <div class="flex flex-col gap-3 max-h-80 overflow-y-auto">
            <div
              v-for="item in items"
              :key="item.id"
              class="flex items-center gap-2"
              :data-e2e="`e2e-TX-equipmentBooking-overlapWarning-item-${item.id}`"
            >
              <i class="sn-icon sn-icon-inventory shrink-0"></i>
              <span class="truncate" :title="`${item.name} ${item.code}`">{{ item.name }} {{ item.code }}</span>
            </div>
          </div>
        </div>
        <div class="modal-footer">
          <button
            type="button"
            class="btn btn-secondary"
            @click="close"
            data-e2e="e2e-BT-equipmentBooking-overlapWarning-changeEvent"
          >
            {{ i18n.t('equipment_bookings.index.overlap_warning_modal.change_event') }}
          </button>
          <button
            type="button"
            class="btn btn-primary"
            @click="confirm"
            data-e2e="e2e-BT-equipmentBooking-overlapWarning-bookAnyway"
          >
            {{ i18n.t('equipment_bookings.index.overlap_warning_modal.book_anyway') }}
          </button>
        </div>
      </div>
    </div>
  </div>
</template>

<script>
import modalMixin from '../../shared/modal_mixin';

export default {
  name: 'OverlapWarningModal',
  emits: ['confirm', 'close'],
  props: {
    items: {
      type: Array,
      required: true
    }
  },
  mixins: [modalMixin],
  data() {
    return {
      sciModal: true,
      modalLevel: 'high'
    };
  },
  mounted() {
    this.$refs.modal.focus();
  },
  methods: {
    confirm() {
      this.$emit('confirm');
    }
  }
};
</script>
