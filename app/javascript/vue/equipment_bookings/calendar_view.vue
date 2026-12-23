<template>
  <div class="calendar-view w-full">
    <ScheduleXCalendar
      v-if="calendarApp"
      :custom-components="customComponents"
      :calendar-app="calendarApp"
      class="w-full h-full"
      data-e2e="e2e-EL-equipmentBooking-calendar"
    />
    <ManageModal
      v-if="selectedEvent"
      :existed-event="selectedEvent"
      :repositoryId="repositoryId"
      :weekStart="datePickerWeekStart"
      @event:updated="fetchEvents(); selectedEvent = null"
      @event:created="fetchEvents(); selectedEvent = null"
      @close="selectedEvent = null"
    />
    <ConfirmationModal
    :title="i18n.t('equipment_bookings.index.delete_modal.title')"
    :description="i18n.t('equipment_bookings.index.delete_modal.description_html')"
    confirmClass="btn btn-danger"
    :confirmText="i18n.t('equipment_bookings.index.delete_modal.delete')"
    ref="deleteEventModal"
    e2eValue='equipmentBooking-deleteEventModal'
  ></ConfirmationModal>
    <RecurringScopeModal
      v-if="recurringEventToDelete"
      mode="delete"
      @confirm="deleteRecurringEvent"
      @close="recurringEventToDelete = null"
    />
    <SendUpdateModal
      v-if="pendingDelete"
      @send="confirmPendingDelete(true)"
      @dont-send="confirmPendingDelete(false)"
      @back="pendingDelete = null"
      @close="pendingDelete = null"
    />
  </div>
</template>

<script>
  import axios from '../../packs/custom_axios.js';
  import { ScheduleXCalendar } from '@schedule-x/vue'
  import { h } from 'vue'
  import { createEventModalPlugin } from '@schedule-x/event-modal'
  import ManageModal from './modals/manage_modal.vue';
  import ViewSettings from './view_settings.vue';
  import StateMixin from '../mixins/user_state_mixin.js';
  import ConfirmationModal from '../shared/confirmation_modal.vue';
  import RecurringScopeModal from './modals/recurring_scope_modal.vue';
  import SendUpdateModal from './modals/send_update_modal.vue';
  import {
    createCalendar,
    createViewDay,
    createViewMonthGrid,
    createViewWeek,
  } from '@schedule-x/calendar'
  import { createEventsServicePlugin } from '@schedule-x/events-service';
  import { createCurrentTimePlugin } from '@schedule-x/current-time'
  import { createScrollControllerPlugin } from '@schedule-x/scroll-controller'
  import { createCalendarControlsPlugin } from '@schedule-x/calendar-controls'

  import 'temporal-polyfill/global'
  import {
    calendar_events_path
  } from '../../routes.js';
import { loadScript } from 'pdfjs-dist';
import escapeHtml from '../shared/escape_html.js';
import { calendarsVariants, eventSubTypeColor, eventSubTypeKey, eventToFormData, hasOtherPeople } from './event_helpers.js';

  let calendarApp = null;

  const calendarControls = createCalendarControlsPlugin();

  export default {
    name: 'CalendarView',
    props: {
      repositoryId: {
        type: Number,
        required: true
      },
      filters: {
        type: Object,
        required: true
      },
      loadEvents: {
        type: Number,
        required: true
      },
      permissions: {
        type: Object,
        required: true
      },
      viewSettings: {
        type: Object,
        default: () => ({})
      },
      initialDate: {
        type: String,
        default: null
      },
      focusEvent: {
        type: Object,
        default: null
      }
    },
    mixins: [StateMixin],
    data() {
      const settings = this.viewSettings || {};
      const firstDayOfWeek = settings.first_day_of_week;
      const viewNames = [createViewDay().name, createViewWeek().name, createViewMonthGrid().name];

      return {
        selectedEvent: null,
        recurringEventToDelete: null,
        pendingDelete: null,
        pendingFocusEventId: null,
        eventsServicePlugin: null,
        eventModalPlugin: null,
        createCurrentTimePlugin: null,
        scrollControllerPlugin: null,
        calendarControlsPlugin: null,
        firstDayOfWeek: [1, 7].includes(firstDayOfWeek) ? firstDayOfWeek : 7, // Monday or Sunday (default)
        defaultView: viewNames.includes(settings.default_view) ? settings.default_view : createViewMonthGrid().name,
        fetchRequestId: 0
      };
    },
    computed: {
      calendarApp() {
        return calendarApp;
      },
      customComponents() {
        return {
          headerContentRightAppend: () => {
            return h(ViewSettings, {
              firstDayOfWeek: this.firstDayOfWeek,
              defaultView: this.defaultView,
              'onUpdate:firstDayOfWeek': this.changeFirstDayOfWeek,
              'onUpdate:defaultView': this.changeDefaultView
            });
          },
          eventModal: ({ calendarEvent }) => {
            return h('div', {
              class: 'p-6 shadow rounded-lg border border-solid !border-sn-super-light-grey',
            },
            [
              h('div', { class: 'flex items-center gap-2 mb-2'},
                [
                  h('div', { class: `h-6 w-6 rounded`, style: { backgroundColor: calendarEvent.color } }),
                  h('h3', { class: 'font-semibold my-0 grow' }, calendarEvent.title),
                  this.permissions.create_equipment_bookings && h('button', {
                    class: 'btn btn-light icon-btn btn-black e2e-BT-equipmentBooking-eventFlyout-duplicate',
                    onClick: () => this.duplicateEvent(calendarEvent)
                  }, h('i', { class: 'sn-icon sn-icon-duplicate' })),
                  this.permissions.manage_equipment_bookings && h('button', {
                    class: 'btn btn-light icon-btn btn-black e2e-BT-equipmentBooking-eventFlyout-edit',
                    onClick: () => this.editEvent(calendarEvent)
                  }, h('i', { class: 'sn-icon sn-icon-edit' })),
                  this.permissions.manage_equipment_bookings && h('button', {
                    class: 'btn btn-light icon-btn btn-black e2e-BT-equipmentBooking-eventFlyout-delete',
                    onClick: () => this.removeEvent(calendarEvent)
                  }, h('i', { class: 'sn-icon sn-icon-delete' }))
                ]
              ),
              h('div', { class: 'flex items-center gap-2 mb-2' }, [
                h('i', { class: 'sn-icon sn-icon-created' }),
                h('span', {}, `${calendarEvent.attributes.start_at_formatted} - ${calendarEvent.attributes.end_at_formatted}`)
              ]),
              calendarEvent.attributes.users && calendarEvent.attributes.users.length > 0 && h('div', { class: 'flex items-center gap-2 mb-2' }, [
                h('i', { class: 'sn-icon sn-icon-user' }),
                h('span', {}, calendarEvent.attributes.users.map(user => user.name).join(', '))
              ]),
              calendarEvent.attributes.subjects && calendarEvent.attributes.subjects.length > 0 && h('div', { class: 'flex items-start gap-2 mb-2' }, [
                h('i', { class: 'sn-icon sn-icon-inventory' }),
                h('div', { class: 'grow min-w-0 break-words' },
                  calendarEvent.attributes.subjects.flatMap((row, index) => [
                    index > 0 && h('span', { class: 'mx-1 text-sn-grey' }, '|'),
                    h('a', {
                      class: 'hover:no-underline record-info-link cursor-pointer',
                      href: row.url
                    }, `${row.name} ${row.code}`)
                  ]).filter(Boolean))
              ]),
              calendarEvent.attributes.description && h('div', { class: 'flex gap-2 mt-2' }, [
                h('i', { class: 'sn-icon sn-icon-info' }),
                h('div', {
                  class: 'grow min-w-0 break-words [&_p]:m-0',
                  'data-e2e': 'e2e-TX-equipmentBooking-eventFlyout-description',
                  onVnodeMounted: (vnode) => window.renderElementSmartAnnotations(vnode.el, 'span')
                }, [
                  h('span', { innerHTML: calendarEvent.attributes.description })
                ])
              ])
            ]);
          },
        };
      },
      eventsUrl() {
        return calendar_events_path();
      },
      datePickerWeekStart() {
        // vue-datepicker uses 0 for Sunday, schedule-x uses 7
        return this.firstDayOfWeek === 7 ? 0 : this.firstDayOfWeek;
      }
    },
    created() {
      const component = this;

      this.eventsServicePlugin = createEventsServicePlugin();
      this.eventModalPlugin = createEventModalPlugin();
      this.createCurrentTimePlugin = createCurrentTimePlugin();
      this.scrollControllerPlugin = createScrollControllerPlugin({
        initialScroll: '07:50'
      });
      this.calendarControlsPlugin = calendarControls;

      calendarApp = createCalendar({
        calendars: calendarsVariants,
        selectedDate: this.initialSelectedDate(),
        timezone: document.querySelector('body').dataset.userTimezone || 'UTC',
        weekOptions: {
          timeAxisFormatOptions: {
            hour: '2-digit',
            hour12: false,
            hourCycle: 'h24'
          }
        },
        firstDayOfWeek: this.firstDayOfWeek,
        views: [
          createViewDay(),
          createViewWeek(),
          createViewMonthGrid(),
        ],
        defaultView: this.defaultView,
        callbacks: {
          onRangeUpdate(range) {
            component.startDate = range.start.toPlainDateTime()['o'];
            component.endDate = range.end.toPlainDateTime()['o'];
            component.fetchEvents();
          },
          beforeRender($app) {
            const range = $app.calendarState.range.value
            component.startDate = range.start.toPlainDateTime()['o'];
            component.endDate = range.end.toPlainDateTime()['o'];
            component.fetchEvents();
          },
          onClickDate(date) {
            if (!component.permissions.create_equipment_bookings) return;

            const now = Temporal.Now.plainDateTimeISO()

            let startAt = now.with({
              year: date.year,
              month: date.month,
              day: date.day,
              minute: 0,
              second: 0,
            });

            let endAt = startAt.add({ hours: 1 });

            component.openEventModatWithDateTime(startAt, endAt);
          },
          onClickDateTime(dateTime) {
            if (!component.permissions.create_equipment_bookings) return;

            const startAt = dateTime.with({ minute: 0, second: 0 });
            const endAt = startAt.add({ hours: 1 });
            component.openEventModatWithDateTime(startAt, endAt);
          },
        }
      }, [this.eventsServicePlugin,
          this.eventModalPlugin,
          this.createCurrentTimePlugin,
          this.scrollControllerPlugin,
          this.calendarControlsPlugin]);
    },
    components: {
      ScheduleXCalendar,
      ManageModal,
      ConfirmationModal,
      RecurringScopeModal,
      SendUpdateModal
    },
    watch: {
      loadEvents() {
        this.fetchEvents();
      },
      focusEvent() {
        if (!this.focusEvent) return;

        this.pendingFocusEventId = this.focusEvent.id;
        this.calendarControlsPlugin.setDate(this.eventStartDate(this.focusEvent));
        this.fetchEvents();
      },
      repositoryId() {
        this.fetchEvents();
      },
      filters: {
        handler() {
          this.fetchEvents();
        },
        deep: true
      }
    },
    methods: {
      changeFirstDayOfWeek(firstDayOfWeek) {
        this.firstDayOfWeek = firstDayOfWeek;
        calendarControls.setFirstDayOfWeek(firstDayOfWeek);
        calendarControls.setView(calendarControls.getView());
        this.saveViewSettings();
      },
      changeDefaultView(defaultView) {
        this.defaultView = defaultView;
        calendarControls.setView(defaultView);
        this.saveViewSettings();
      },
      saveViewSettings() {
        const viewSettings = {
          first_day_of_week: this.firstDayOfWeek,
          default_view: this.defaultView
        };
        this.setUserState('equipment_bookings_view_settings', viewSettings);
        this.$emit('update:viewSettings', viewSettings);
      },
      initialSelectedDate() {
        if (!this.initialDate) return Temporal.now;

        try {
          return Temporal.PlainDate.from(this.initialDate);
        } catch (e) {
          return Temporal.now;
        }
      },
      recurringIcon() {
        return '<i class="sn-icon sn-icon-refresh sx__event-icon sx__recurring-icon" data-e2e="e2e-IC-equipmentBooking-recurring"></i>';
      },
      itemsLabel(repositoryRows) {
        if (!repositoryRows || repositoryRows.length === 0) return '';
        if (repositoryRows.length === 1) return escapeHtml(repositoryRows[0].name);

        return escapeHtml(this.i18n.t('equipment_bookings.index.items_count', { count: repositoryRows.length }));
      },
      openEventModatWithDateTime(startAt, endAt) {
        this.selectedEvent = {
          id: null,
          event_name: '',
          start_at: startAt.toString().substring(0, 16).replace('T', ' '),
          end_at: endAt.toString().substring(0, 16).replace('T', ' '),
          event_type: 'equipment_booking',
          event_sub_type: 'calibration',
          full_day: false,
          users: [],
          repository_row_ids: [],
          description: ''
        }
      },
      duplicateEvent(event) {
        this.selectedEvent = {
          id: null,
          event_name: event.title,
          start_at: null,
          end_at: null,
          event_type: event.attributes.event_type,
          full_day: event.attributes.full_day,
          users: event.attributes.users.map(user => user.id),
          repository_row_ids: event.attributes.subjects.map(row => row.id),
          event_sub_type: event.attributes.event_sub_type,
          description: event.attributes.description || ''
        }
      },
      editEvent(event) {
        this.selectedEvent = eventToFormData(event);
      },
      async removeEvent(event) {
        if (event.attributes.recurring) {
          this.recurringEventToDelete = event;
          return;
        }

        if (await this.$refs.deleteEventModal.show()) {
          this.askSendDelete(event);
        }
      },
      deleteRecurringEvent(scope) {
        const event = this.recurringEventToDelete;
        this.recurringEventToDelete = null;
        this.askSendDelete(event, { scope, occurrence_start_at: event.attributes.occurrence_start_at });
      },
      askSendDelete(event, params = {}) {
        if (!hasOtherPeople(event.attributes.users.map((user) => user.id))) {
          this.deleteEvent(event, { ...params, notify: false });
          return;
        }

        this.pendingDelete = { event, params };
      },
      confirmPendingDelete(notify) {
        const { event, params } = this.pendingDelete;
        this.pendingDelete = null;
        this.deleteEvent(event, { ...params, notify });
      },
      deleteEvent(event, params = {}) {
        axios.delete(event.attributes.urls.delete_url, { params })
          .then(() => {
            this.fetchEvents();
          })
          .catch((error) => {
            HelperModule.flashAlertMsg(error.response?.data?.errors || this.i18n.t('errors.general'), 'danger');
          });
      },

      eventStartDate(event) {
        if (event.attributes.full_day) return Temporal.PlainDate.from(event.attributes.start_at_string);

        const timezone = document.querySelector('body').dataset.userTimezone || 'UTC';
        return Temporal.Instant.from(event.attributes.start_at_string).toZonedDateTimeISO(timezone).toPlainDate();
      },
      openPendingFocusEvent(events) {
        const eventId = this.pendingFocusEventId;
        if (!eventId || !events.some((event) => event.id === eventId)) return;

        this.pendingFocusEventId = null;

        this.$nextTick(() => {
          const calendarEvent = this.eventsServicePlugin.$app?.calendarEvents.list.value
            .find((event) => event.id === eventId);
          if (!calendarEvent) return;

          const element = this.$el.querySelector(`[data-event-id="${CSS.escape(String(eventId))}"]`);
          // The month grid can hide the event behind "+N more"; anchor the fly-out to the calendar instead
          const rect = (element ?? this.$el).getBoundingClientRect();

          this.eventModalPlugin.calendarEventElement.value = element;
          this.eventModalPlugin.setCalendarEvent(calendarEvent, rect);
        });
      },
      fetchEvents() {
        if (!this.repositoryId) return;

        const params = {
          parent_type: 'Repository',
          parent_id: this.repositoryId,
          filters: this.filters,
          start_date: this.startDate,
          end_date: this.endDate,
          event_type: 'equipment_booking'
        };
        // Several fetches can be in flight (e.g. navigating to a searched event); only the latest may apply
        this.fetchRequestId += 1;
        const requestId = this.fetchRequestId;
        axios.get(this.eventsUrl, { params })
          .then(response => {
            if (requestId !== this.fetchRequestId) return;

            let events = response.data.data.map((event) => {
              let start, end, labelMonthGrid, labelTimeGrid;

              if (event.attributes.full_day) {
                start = Temporal.PlainDate.from(event.attributes.start_at_string);
                end = Temporal.PlainDate.from(event.attributes.end_at_string);
              } else {
                start = Temporal.Instant.from(event.attributes.start_at_string).toZonedDateTimeISO('UTC');
                end = Temporal.Instant.from(event.attributes.end_at_string).toZonedDateTimeISO('UTC');
              }

              const itemsLabel = this.itemsLabel(event.attributes.subjects);
              const itemsMonthGrid = itemsLabel ? ` <span class="sx__event-items">· ${itemsLabel}</span>` : '';
              const itemsTimeGrid = itemsLabel ? `<div class="sx__time-grid-event-items truncate">${itemsLabel}</div>` : '';
              const recurringIcon = event.attributes.recurring ? this.recurringIcon() : '';

              const startTime = event.attributes.start_at_formatted.split(' ')[event.attributes.start_at_formatted.split(' ').length - 1]
              const endTime = event.attributes.end_at_formatted.split(' ')[event.attributes.end_at_formatted.split(' ').length - 1]

              if (event.attributes.full_day) {
                labelMonthGrid = `${recurringIcon}${escapeHtml(event.attributes.name)}${itemsMonthGrid}`;
                labelTimeGrid = `<div class="sx__time-grid-event-title">${recurringIcon}${escapeHtml(event.attributes.name)}</div>${itemsTimeGrid}`;
              } else {
                labelMonthGrid = `${recurringIcon}${startTime} ${escapeHtml(event.attributes.name)}${itemsMonthGrid}`;
                labelTimeGrid = `<div class="sx__time-grid-event-title">${recurringIcon}${escapeHtml(event.attributes.name)}</div>
                                 ${itemsTimeGrid}
                                 <div class="sx__time-grid-event-time">
                                   <svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg" class="sx__event-icon"><g id="SVGRepo_bgCarrier" stroke-width="0"></g><g id="SVGRepo_tracerCarrier" stroke-linecap="round" stroke-linejoin="round"></g><g id="SVGRepo_iconCarrier"><path d="M12 8V12L15 15" stroke="var(--sx-color-on-calibration-container)" stroke-width="2" stroke-linecap="round"></path><circle cx="12" cy="12" r="9" stroke="var(--sx-color-on-calibration-container)" stroke-width="2"></circle></g></svg>
                                   ${startTime} - ${endTime}
                                 </div>`;
              }

              return {
                id: event.id,
                title: event.attributes.name,
                start: start,
                end: end,
                color: eventSubTypeColor(event.attributes.event_sub_type),
                attributes: event.attributes,
                calendarId: eventSubTypeKey(event.attributes.event_sub_type) || 'no_type',
                _customContent: {
                  monthGrid: labelMonthGrid,
                  timeGrid: labelTimeGrid
                }
              };
            });
            this.eventsServicePlugin.set(events);
            this.openPendingFocusEvent(events);
          })
          .catch(error => {
            if (requestId !== this.fetchRequestId) return;

            console.error('Error fetching events:', error);
          });
      }
    }
  };
</script>
