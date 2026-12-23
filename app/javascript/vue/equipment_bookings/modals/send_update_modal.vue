<template>
  <div ref="modal" class="modal" tabindex="-1" role="dialog" @keydown.esc.stop="back">
    <div class="modal-dialog" role="document" data-e2e="e2e-MD-equipmentBooking-sendUpdate">
      <div class="modal-content">
        <div class="modal-header">
          <button
            type="button"
            class="close"
            aria-label="Close"
            @click="back"
            data-e2e="e2e-BT-equipmentBooking-sendUpdate-close"
          >
            <i class="sn-icon sn-icon-close"></i>
          </button>
          <h4 class="modal-title truncate !block" data-e2e="e2e-TX-equipmentBooking-sendUpdate-title">
            {{ i18n.t('equipment_bookings.index.send_update_modal.title') }}
          </h4>
        </div>
        <div class="modal-body">
          <p class="mb-0" data-e2e="e2e-TX-equipmentBooking-sendUpdate-description">
            {{ i18n.t('equipment_bookings.index.send_update_modal.description') }}
          </p>
        </div>
        <div class="modal-footer">
          <button
            type="button"
            class="btn btn-light mr-auto"
            @click="back"
            data-e2e="e2e-BT-equipmentBooking-sendUpdate-back"
          >
            {{ i18n.t('equipment_bookings.index.send_update_modal.back_to_editing') }}
          </button>
          <button
            type="button"
            class="btn btn-secondary"
            @click="$emit('dont-send')"
            data-e2e="e2e-BT-equipmentBooking-sendUpdate-dontSend"
          >
            {{ i18n.t('equipment_bookings.index.send_update_modal.dont_send') }}
          </button>
          <button
            type="button"
            class="btn btn-primary"
            @click="$emit('send')"
            data-e2e="e2e-BT-equipmentBooking-sendUpdate-send"
          >
            {{ i18n.t('equipment_bookings.index.send_update_modal.send') }}
          </button>
        </div>
      </div>
    </div>
  </div>
</template>

<script>
import modalMixin from '../../shared/modal_mixin';

// Asks whether to notify the people on an event about a change: Send / Don't send / Back to editing.
// Closing the modal (X, esc, backdrop) counts as going back, so nothing is saved.
export default {
  name: 'SendUpdateModal',
  emits: ['send', 'dont-send', 'back', 'close'],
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
    back() {
      this.$emit('back');
    }
  }
};
</script>
