<template>
  <GeneralDropdown position="right">
    <template #field>
      <button
        type="button"
        class="btn btn-light icon-btn btn-black"
        data-e2e="e2e-BT-equipmentBooking-viewSettings"
      >
        <i class="sn-icon sn-icon-settings"></i>
      </button>
    </template>
    <template #flyout>
      <div class="flex flex-col gap-4 p-2" data-e2e="e2e-DD-equipmentBooking-viewSettings">
        <div class="flex flex-col gap-2">
          <span class="sci-label font-bold">{{ i18n.t('equipment_bookings.index.view_settings.start_week_on') }}</span>
          <PillTabGroup
            size="sm"
            :tabs="weekStartTabs"
            :modelValue="firstDayOfWeek"
            :ariaLabel="i18n.t('equipment_bookings.index.view_settings.start_week_on')"
            @update:modelValue="$emit('update:firstDayOfWeek', $event)"
            data-e2e="e2e-TG-equipmentBooking-viewSettings-startWeekOn"
          />
        </div>
        <div class="flex flex-col gap-2">
          <span class="sci-label font-bold">{{ i18n.t('equipment_bookings.index.view_settings.default_view') }}</span>
          <PillTabGroup
            size="sm"
            :tabs="defaultViewTabs"
            :modelValue="defaultView"
            :ariaLabel="i18n.t('equipment_bookings.index.view_settings.default_view')"
            @update:modelValue="$emit('update:defaultView', $event)"
            data-e2e="e2e-TG-equipmentBooking-viewSettings-defaultView"
          />
        </div>
      </div>
    </template>
  </GeneralDropdown>
</template>

<script>
import { createViewDay, createViewMonthGrid, createViewWeek } from '@schedule-x/calendar';
import GeneralDropdown from '../shared/general_dropdown.vue';
import PillTabGroup from '../shared/pill_tab_group.vue';

export default {
  name: 'ViewSettings',
  props: {
    firstDayOfWeek: {
      type: Number,
      required: true
    },
    defaultView: {
      type: String,
      required: true
    }
  },
  emits: ['update:firstDayOfWeek', 'update:defaultView'],
  components: {
    GeneralDropdown,
    PillTabGroup
  },
  computed: {
    weekStartTabs() {
      return [
        { id: 1, label: this.i18n.t('equipment_bookings.index.view_settings.monday') },
        { id: 7, label: this.i18n.t('equipment_bookings.index.view_settings.sunday') }
      ];
    },
    defaultViewTabs() {
      return [
        { id: createViewDay().name, label: this.i18n.t('equipment_bookings.index.view_settings.day') },
        { id: createViewWeek().name, label: this.i18n.t('equipment_bookings.index.view_settings.week') },
        { id: createViewMonthGrid().name, label: this.i18n.t('equipment_bookings.index.view_settings.month') }
      ];
    }
  }
};
</script>
