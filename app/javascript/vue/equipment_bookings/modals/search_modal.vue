<template>
  <div ref="modal" class="modal" tabindex="-1" role="dialog" @keydown.esc.stop="close">
    <div class="modal-dialog" role="document" data-e2e="e2e-MD-equipmentBooking-search">
      <div class="modal-content">
        <div class="modal-header">
          <button
            type="button"
            class="close"
            aria-label="Close"
            @click="close"
            data-e2e="e2e-BT-equipmentBooking-search-close"
          >
            <i class="sn-icon sn-icon-close"></i>
          </button>
          <h4 class="modal-title truncate !block" data-e2e="e2e-TX-equipmentBooking-search-title">
            {{ i18n.t('equipment_bookings.index.search_modal.title') }}
          </h4>
        </div>
        <div class="modal-body">
          <div class="sci-input-container-v2 left-icon mb-4">
            <input
              ref="input"
              type="text"
              class="sci-input-field"
              v-model="query"
              :placeholder="i18n.t('equipment_bookings.index.search_modal.placeholder')"
              @input="debouncedSearch"
              data-e2e="e2e-IF-equipmentBooking-search-query"
            />
            <i class="sn-icon sn-icon-search"></i>
          </div>
          <div
            ref="results"
            class="max-h-[400px] overflow-y-auto"
            @scroll="loadMoreOnScroll"
            data-e2e="e2e-EL-equipmentBooking-search-results"
          >
            <div
              v-for="event in events"
              :key="event.id"
              class="flex items-center gap-3 py-2 pr-2 cursor-pointer hover:bg-sn-super-light-grey
                     border-0 border-b border-solid border-sn-light-grey"
              @click="selectEvent(event)"
              :data-e2e="`e2e-EL-equipmentBooking-search-result-${event.id}`"
            >
              <div class="w-1 self-stretch rounded shrink-0" :style="{ backgroundColor: eventColor(event) }"></div>
              <div class="flex flex-col items-center w-8 shrink-0">
                <span class="font-semibold leading-5">{{ startDate(event).day }}</span>
                <span class="text-xs text-sn-grey">{{ startDate(event).toLocaleString('en', { month: 'short' }) }}</span>
              </div>
              <div class="flex flex-col grow min-w-0">
                <span class="font-semibold truncate" :title="event.attributes.name">{{ event.attributes.name }}</span>
                <span class="text-xs text-sn-grey truncate">{{ timeRange(event) }}</span>
              </div>
              <button
                type="button"
                class="btn btn-light icon-btn btn-black shrink-0"
                @click.stop="selectEvent(event)"
                data-e2e="e2e-BT-equipmentBooking-search-open"
              >
                <i class="sn-icon sn-icon-open"></i>
              </button>
            </div>
            <div
              v-if="!loading && events.length === 0"
              class="py-4 text-center text-sn-grey"
              data-e2e="e2e-TX-equipmentBooking-search-noResults"
            >
              {{ i18n.t('equipment_bookings.index.search_modal.no_results') }}
            </div>
            <div v-if="loading" class="flex justify-center py-2">
              <div class="sci-loader"></div>
            </div>
          </div>
        </div>
        <div class="modal-footer">
          <button
            type="button"
            class="btn btn-secondary"
            @click="close"
            data-e2e="e2e-BT-equipmentBooking-search-closeFooter"
          >
            {{ i18n.t('equipment_bookings.index.search_modal.close') }}
          </button>
        </div>
      </div>
    </div>
  </div>
</template>

<script>
import 'temporal-polyfill/global';
import axios from '../../../packs/custom_axios.js';
import modalMixin from '../../shared/modal_mixin';
import { debounce } from '../../shared/debounce.js';
import { eventSubTypeColor } from '../event_helpers.js';
import { search_calendar_events_path } from '../../../routes.js';

export default {
  name: 'EquipmentBookingsSearchModal',
  emits: ['select', 'close'],
  mixins: [modalMixin],
  data() {
    return {
      sciModal: true,
      query: '',
      events: [],
      nextCursor: null,
      loading: false,
      requestId: 0
    };
  },
  created() {
    this.debouncedSearch = debounce(this.search, 300);
  },
  mounted() {
    this.$nextTick(() => this.$refs.input.focus());
    this.search();
  },
  computed: {
    timezone() {
      return document.body.dataset.userTimezone || 'UTC';
    }
  },
  methods: {
    search() {
      this.events = [];
      this.nextCursor = null;
      this.fetchEvents();
    },
    loadMoreOnScroll() {
      const { results } = this.$refs;
      if (this.loading || !this.nextCursor) return;
      if (results.scrollTop + results.clientHeight < results.scrollHeight - 50) return;

      this.fetchEvents(this.nextCursor);
    },
    fetchEvents(cursor = null) {
      this.requestId += 1;
      const { requestId } = this;
      this.loading = true;

      axios.get(search_calendar_events_path({ query: this.query, cursor }))
        .then((response) => {
          if (requestId !== this.requestId) return;

          this.events.push(...response.data.data);
          this.nextCursor = response.data.meta?.next_cursor;
          this.loading = false;
        })
        .catch(() => {
          if (requestId !== this.requestId) return;

          this.loading = false;
          HelperModule.flashAlertMsg(this.i18n.t('errors.general'), 'danger');
        });
    },
    startDate(event) {
      if (event.attributes.full_day) {
        return Temporal.PlainDate.from(event.attributes.start_at_string);
      }

      return Temporal.Instant.from(event.attributes.start_at_string).toZonedDateTimeISO(this.timezone).toPlainDate();
    },
    eventColor(event) {
      return eventSubTypeColor(event.attributes.event_sub_type);
    },
    timeRange(event) {
      const { start_at_formatted: startAt, end_at_formatted: endAt, full_day: fullDay } = event.attributes;
      if (fullDay) {
        return startAt === endAt ? startAt : `${startAt} - ${endAt}`;
      }

      const [startDate, startTime] = this.splitDateTime(startAt);
      const [endDate, endTime] = this.splitDateTime(endAt);
      return startDate === endDate ? `${startTime} - ${endTime}` : `${startAt} - ${endAt}`;
    },
    splitDateTime(formatted) {
      const i = formatted.lastIndexOf(' ');
      return [formatted.slice(0, i), formatted.slice(i + 1)];
    },
    selectEvent(event) {
      this.$emit('select', event);
      this.close();
    }
  }
};
</script>
