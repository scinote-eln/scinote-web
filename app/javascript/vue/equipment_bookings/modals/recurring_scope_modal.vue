<template>
  <div ref="modal" class="modal" tabindex="-1" role="dialog" @keydown.esc.stop="close">
    <div class="modal-dialog" role="document" data-e2e="e2e-MD-equipmentBooking-recurringScope">
      <div class="modal-content">
        <div class="modal-header">
          <button
            type="button"
            class="close"
            aria-label="Close"
            @click="close"
            data-e2e="e2e-BT-equipmentBooking-recurringScope-close"
          >
            <i class="sn-icon sn-icon-close"></i>
          </button>
          <h4 class="modal-title truncate !block" data-e2e="e2e-TX-equipmentBooking-recurringScope-title">
            {{ title }}
          </h4>
        </div>
        <div class="modal-body">
          <p class="mb-4" data-e2e="e2e-TX-equipmentBooking-recurringScope-description">
            {{ description }}
          </p>
          <div class="flex flex-col gap-3">
            <label
              v-for="option in options"
              :key="option.value"
              class="flex items-center gap-2 mb-0 font-normal cursor-pointer"
            >
              <span class="sci-radio-container">
                <input
                  type="radio"
                  class="sci-radio"
                  name="recurring_scope"
                  v-model="scope"
                  :value="option.value"
                  :data-e2e="`e2e-RB-equipmentBooking-recurringScope-${option.value}`"
                />
                <span class="sci-radio-label"></span>
              </span>
              <span>{{ option.label }}</span>
            </label>
          </div>
        </div>
        <div class="modal-footer">
          <button
            type="button"
            class="btn btn-secondary"
            @click="close"
            data-e2e="e2e-BT-equipmentBooking-recurringScope-cancel"
          >
            {{ i18n.t('general.cancel') }}
          </button>
          <button
            type="button"
            :class="mode === 'delete' ? 'btn btn-danger' : 'btn btn-primary'"
            @click="confirm"
            data-e2e="e2e-BT-equipmentBooking-recurringScope-confirm"
          >
            {{ confirmText }}
          </button>
        </div>
      </div>
    </div>
  </div>
</template>

<script>
import modalMixin from '../../shared/modal_mixin';

export default {
  name: 'RecurringScopeModal',
  emits: ['confirm', 'close'],
  props: {
    mode: {
      type: String,
      default: 'edit',
      validator: (value) => ['edit', 'delete'].includes(value)
    }
  },
  mixins: [modalMixin],
  data() {
    return {
      sciModal: true,
      modalLevel: 'high',
      scope: 'this'
    };
  },
  mounted() {
    this.$refs.modal.focus();
  },
  computed: {
    title() {
      return this.i18n.t(`equipment_bookings.index.recurring_scope_modal.${this.mode}_title`);
    },
    description() {
      return this.i18n.t(`equipment_bookings.index.recurring_scope_modal.${this.mode}_description`);
    },
    confirmText() {
      return this.i18n.t(`equipment_bookings.index.recurring_scope_modal.${this.mode === 'delete' ? 'delete' : 'save'}`);
    },
    options() {
      return [
        { value: 'this', label: this.i18n.t('equipment_bookings.index.recurring_scope_modal.this_event') },
        { value: 'following', label: this.i18n.t('equipment_bookings.index.recurring_scope_modal.following_events') },
        { value: 'all', label: this.i18n.t('equipment_bookings.index.recurring_scope_modal.all_events') }
      ];
    }
  },
  methods: {
    confirm() {
      this.$emit('confirm', this.scope);
    }
  }
};
</script>
