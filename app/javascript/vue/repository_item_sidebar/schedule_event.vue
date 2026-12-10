<template>
  <div class="group flex items-stretch gap-2 rounded px-2 py-1 -mx-2 hover:bg-sn-super-light-grey"
       :data-e2e="`e2e-CO-itemCard-equipmentBooking-event${event.id}`">
    <div class="flex shrink-0 -my-1 py-1 px-1 -mx-1"
         :data-sn-tooltip="typeLabel"
         :data-e2e="`e2e-EL-itemCard-equipmentBooking-event${event.id}-type`">
      <div class="w-1 rounded" :style="{ backgroundColor: typeColor }"></div>
    </div>
    <div class="flex flex-col min-w-0 grow" :class="{ 'text-sn-grey-700': past }">
      <span class="truncate" :title="event.attributes.name">{{ event.attributes.name }}</span>
      <span>{{ event.attributes.start_at_formatted }} - {{ event.attributes.end_at_formatted }}</span>
    </div>
    <button v-if="canEdit"
            class="btn btn-light icon-btn btn-black self-center shrink-0 opacity-0 group-hover:opacity-100 focus:opacity-100"
            :title="i18n.t('repositories.equipment_booking.edit_event')"
            @click="$emit('edit', event)"
            :data-e2e="`e2e-BT-itemCard-equipmentBooking-event${event.id}-edit`">
      <i class="sn-icon sn-icon-edit"></i>
    </button>
  </div>
</template>

<script>
import tooltipMixin from '../mixins/tooltipMixin.js';
import { eventSubTypeColor, eventSubTypeLabel } from '../equipment_bookings/event_helpers.js';

export default {
  name: 'ScheduleEvent',
  mixins: [tooltipMixin],
  emits: ['edit'],
  props: {
    event: { type: Object, required: true },
    past: { type: Boolean, default: false },
    canEdit: { type: Boolean, default: false }
  },
  computed: {
    typeColor() {
      return eventSubTypeColor(this.event.attributes.event_sub_type);
    },
    typeLabel() {
      return eventSubTypeLabel(this.i18n, this.event.attributes.event_sub_type);
    }
  }
};
</script>
