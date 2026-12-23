<template>
  <div ref="modal" class="modal" tabindex="-1" role="dialog">
    <div class="modal-dialog" role="document" data-e2e="e2e-MD-equipmentBooking-manageEvent">
      <div class="modal-content">
        <div class="modal-header">
          <button type="button" class="close" data-dismiss="modal" aria-label="Close" data-e2e="e2e-BT-equipmentBooking-manageEvent-close">
            <i class="sn-icon sn-icon-close"></i>
          </button>
          <h4 v-if="event.id" class="modal-title truncate !block" id="edit-project-modal-label" data-e2e="e2e-TX-equipmentBooking-manageEvent-titleUpdate">
            {{ i18n.t('equipment_bookings.index.manage_modal.update_title') }}
          </h4>
          <h4 v-else class="modal-title truncate !block" id="edit-project-modal-label" data-e2e="e2e-TX-equipmentBooking-manageEvent-titleCreate">
            {{ i18n.t('equipment_bookings.index.manage_modal.create_title') }}
          </h4>
        </div>
        <div class="modal-body">
          <div class="flex flex-col gap-4">
            <div>
              <span class="sci-label">
                {{ i18n.t('equipment_bookings.index.manage_modal.event_name') }}
              </span>
              <div class="sci-input-container-v2">
                <input
                  type="text"
                  ref="eventNameInput"
                  v-model="event.event_name"
                  :placeholder="i18n.t('equipment_bookings.index.manage_modal.event_name')"
                  data-e2e="e2e-IF-equipmentBooking-manageEvent-name"
                />
              </div>
            </div>
            <div>
              <RepositoryRowSelector
                :preSelectedRepository="repositoryId"
                :hideRepositorySelector="true"
                :multiple="true"
                :pinPreselectedRows="true"
                :preSelectedRows="initialRowIds"
                :disableRowSelection="lockRowSelection"
                @change="event.repository_row_ids = $event || []"
                dataE2e="equipmentBooking-manageEvent"
              />
            </div>
            <div>
              <span class="sci-label">
                {{ i18n.t('equipment_bookings.index.manage_modal.event_type') }}
              </span>
              <SelectDropdown
                :options="eventTypes"
                :searchable="false"
                :value="event.event_sub_type"
                @change="event.event_sub_type = $event"
                e2eValue="e2e-DD-equipmentBooking-manageEvent-eventType"
              ></SelectDropdown>
            </div>
            <div class="flex gap-2">
              <div class="grow">
                <span class="sci-label">
                  {{ i18n.t('equipment_bookings.index.manage_modal.start_date') }}
                </span>
                <DateTimePicker
                  :key="event.full_day"
                  @change="event.start_at = $event"
                  :defaultValue="event.start_at"
                  :mode="event.full_day ? 'date' : 'datetime'"
                  size="mb"
                  :error="event.start_at && event.end_at && notValidDates"
                  :clearable="false"
                  :week-start="weekStart"
                  dataE2e="e2e-DP-equipmentBooking-manageEvent-startDate"
                />
              </div>
              <div class="flex items-center h-10 mt-5 shrink-0">
                {{ i18n.t('equipment_bookings.index.manage_modal.until') }}
              </div>
              <div class="grow">
                <span class="sci-label">
                  {{ i18n.t('equipment_bookings.index.manage_modal.end_date') }}
                </span>
                <DateTimePicker
                  :key="event.full_day"
                  @change="event.end_at = $event"
                  :defaultValue="event.end_at"
                  :mode="event.full_day ? 'date' : 'datetime'"
                  size="mb"
                  :clearable="false"
                  :error="event.start_at && event.end_at && notValidDates"
                  :week-start="weekStart"
                  dataE2e="e2e-DP-equipmentBooking-manageEvent-endDate"
                />
              </div>
            </div>
            <div class="flex items-center gap-2">
              <span class="sci-checkbox-container">
                <input
                  type="checkbox"
                  class="sci-checkbox"
                  v-model="event.full_day"
                  data-e2e="e2e-CB-equipmentBooking-manageEvent-fullDay"
                />
                <span class="sci-checkbox-label"></span>
              </span>
              <span class="sci-label">{{ i18n.t('equipment_bookings.index.manage_modal.full_day_event') }}</span>
            </div>
            <template v-if="!event.recurring_event_id">
            <div>
              <span class="sci-label">{{ i18n.t('equipment_bookings.index.manage_modal.frequency') }}</span>
              <SelectDropdown
                :options="frequencies"
                :searchable="false"
                :value="event.frequency"
                @change="event.frequency = $event"
                e2eValue="e2e-DD-equipmentBooking-manageEvent-frequency"
              ></SelectDropdown>
            </div>
            <div
              v-if="event.frequency === 'CUSTOM'"
              class="rounded p-4 bg-sn-super-light-grey"
              data-e2e="e2e-CT-equipmentBooking-manageEvent-customFrequency"
            >
              <div class="flex items-center">
                <span class="mr-4">{{ i18n.t('equipment_bookings.index.manage_modal.repeat_every') }}</span>
                <div class="sci-input-container-v2 w-24 mr-1" :class="{ 'error': !validInterval }">
                  <input
                    type="number"
                    class="!bg-white"
                    min="1"
                    step="1"
                    v-model.number="event.interval"
                    data-e2e="e2e-IF-equipmentBooking-manageEvent-interval"
                  />
                </div>
                <div class="w-32">
                  <SelectDropdown
                    class="bg-white"
                    :options="customFrequencyUnits"
                    :searchable="false"
                    :value="event.interval_unit"
                    @change="event.interval_unit = $event"
                    e2eValue="e2e-DD-equipmentBooking-manageEvent-intervalUnit"
                  ></SelectDropdown>
                </div>
              </div>
              <div class="sci-label mt-4 !text-sn-grey-700">
                {{ i18n.t('equipment_bookings.index.manage_modal.ends') }}
              </div>
              <div class="flex items-start gap-1 flex-col">
                <div class="flex items-center gap-2 h-11">
                  <span class="sci-radio-container">
                    <input type="radio" class="sci-radio" v-model="event.repeat_mode" value="infinite" />
                    <span class="sci-radio-label"></span>
                  </span>
                  <span class="sci-label">{{ i18n.t('equipment_bookings.index.manage_modal.never') }}</span>
                </div>
                <div class="flex items-center gap-2">
                  <span class="sci-radio-container">
                    <input type="radio" class="sci-radio" v-model="event.repeat_mode" value="occurrences" />
                    <span class="sci-radio-label"></span>
                  </span>
                  <div class="sci-label w-12">{{ i18n.t('equipment_bookings.index.manage_modal.after') }}</div>
                  <div class="sci-input-container-v2 w-24 ml-10" :class="{ 'error': !validRepeatCount }">
                    <input
                      type="number"
                      class="!bg-white"
                      min="1"
                      step="1"
                      v-model.number="event.repeat_count"
                      data-e2e="e2e-IF-equipmentBooking-manageEvent-repeatCount"
                    />
                  </div>
                  <span class="sci-label">{{ i18n.t('equipment_bookings.index.manage_modal.occasions') }}</span>
                </div>
                <div class="flex items-center gap-2">
                  <span class="sci-radio-container">
                    <input type="radio" class="sci-radio" v-model="event.repeat_mode" value="end_date" />
                    <span class="sci-radio-label"></span>
                  </span>
                  <div class="sci-label w-12">{{ i18n.t('equipment_bookings.index.manage_modal.on_date') }}</div>
                  <DateTimePicker
                    class="ml-10"
                    @change="event.repeat_until = $event"
                    :defaultValue="event.repeat_until"
                    mode="date"
                    size="mb"
                    :clearable="false"
                    :error="!validRepeatUntil"
                    :week-start="weekStart"
                    dataE2e="e2e-DP-equipmentBooking-manageEvent-repeatUntil"
                  />
                </div>
              </div>
            </div>
            </template>
            <div>
              <span class="sci-label">
                {{ i18n.t('equipment_bookings.index.manage_modal.people') }}
              </span>
              <SelectDropdown
              :optionsUrl="usersUrl"
              :multiple="true"
              :withCheckboxes="true"
              :searchable="true"
              :value="event.users"
              @change="event.users = $event"
              :option-renderer="usersRenderer"
              :label-renderer="usersRenderer"
              e2eValue="e2e-DD-equipmentBooking-manageEvent-people"
              ></SelectDropdown>
            </div>
            <div data-e2e="e2e-IF-equipmentBooking-manageEvent-description">
              <span class="sci-label">
                {{ i18n.t('equipment_bookings.index.manage_modal.description') }}
              </span>
              <TinymceEditor
                v-model="event.description"
                textareaId="calendarEventDescriptionInput"
                :placeholder="i18n.t('equipment_bookings.index.manage_modal.description_placeholder')"
              ></TinymceEditor>
              <div v-if="descriptionTooLong" class="text-sn-delete-red text-xs mt-1">
                {{ i18n.t('equipment_bookings.index.manage_modal.description_too_long', { max: descriptionMaxLength }) }}
              </div>
            </div>
          </div>
        </div>
        <div class="modal-footer">
          <button
            type="button"
            class="btn btn-secondary"
            data-dismiss="modal"
            data-e2e="e2e-BT-equipmentBooking-manageEvent-close"
          >
            {{ i18n.t('general.close') }}
          </button>
          <button
            v-if="event.id"
            type="button"
            class="btn btn-primary"
            :disabled="disabled"
            @click="updateEvent"
            data-e2e="e2e-BT-equipmentBooking-manageEvent-update"
          >
            {{ i18n.t('equipment_bookings.index.manage_modal.update_event') }}
          </button>
          <button
            v-else
            type="button"
            class="btn btn-primary"
            :disabled="disabled"
            @click="createEvent"
            data-e2e="e2e-BT-equipmentBooking-manageEvent-create"
          >
            {{ i18n.t('equipment_bookings.index.manage_modal.create_event') }}
          </button>
        </div>
      </div>
    </div>
    <teleport to="body">
      <RecurringScopeModal
        v-if="showRecurringScopeModal"
        mode="edit"
        @confirm="onRecurringScopeConfirm"
        @close="showRecurringScopeModal = false"
      />
      <OverlapWarningModal
        v-if="showOverlapModal"
        :items="overlapItems"
        @confirm="onOverlapConfirm"
        @close="onOverlapClose"
      />
      <SendUpdateModal
        v-if="showSendUpdateModal"
        @send="onSendUpdate(true)"
        @dont-send="onSendUpdate(false)"
        @back="onSendUpdateBack"
        @close="onSendUpdateBack"
      />
    </teleport>
  </div>
</template>

<script>

import modalMixin from '../../shared/modal_mixin';
import SelectDropdown from '../../shared/select_dropdown.vue';
import RepositoryRowSelector from '../../shared/repository_row_selector.vue';
import usersRenderer from '../../shared/select_dropdown_renderers/user.vue';
import DateTimePicker from '../../shared/date_time_picker.vue';
import TinymceEditor from '../../shared/tinymce_editor.vue';
import RecurringScopeModal from './recurring_scope_modal.vue';
import OverlapWarningModal from './overlap_warning_modal.vue';
import SendUpdateModal from './send_update_modal.vue';
import { hasOtherPeople } from '../event_helpers.js';
import axios from '../../../packs/custom_axios.js';
import {
  rows_list_team_repositories_path,
  assigned_users_equipment_bookings_path,
  calendar_events_path,
  calendar_event_path,
  check_create_overlaps_calendar_events_path,
  check_update_overlaps_calendar_event_path
} from '../../../routes.js';

export default {
  name: 'EventManageModal',
  props: {
    repositoryId: {
      type: Number,
      required: true
    },
    existedEvent: {
      type: Object,
      required: false
    },
    repositoryRowIds: {
      type: Array,
      default: () => []
    },
    lockRowSelection: {
      type: Boolean,
      default: false
    },
    weekStart: {
      type: Number,
      default: 0
    }
  },
  data() {
    return {
      creating: false,
      showRecurringScopeModal: false,
      showOverlapModal: false,
      showSendUpdateModal: false,
      pendingUpdatePayload: null,
      overlapItems: [],
      pendingSubmit: null,
      teamId: null,
      initialRowIds: [],
      eventTypes: [
        ['calibration', this.i18n.t('equipment_bookings.index.sidebar.event_types.calibration')],
        ['maintenance', this.i18n.t('equipment_bookings.index.sidebar.event_types.maintenance')],
        ['usage', this.i18n.t('equipment_bookings.index.sidebar.event_types.usage')],
        ['no_type', this.i18n.t('equipment_bookings.index.sidebar.event_types.other')]
      ],
      event: {
        event_name: '',
        repository_row_ids: [...this.repositoryRowIds],
        event_type: 'equipment_booking',
        event_sub_type: 'calibration',
        start_at: null,
        end_at: null,
        full_day: false,
        frequency: 'ONCE',
        interval: 1,
        interval_unit: 'MONTHLY',
        repeat_mode: 'infinite',
        repeat_count: 1,
        repeat_until: this.todayString(),
        users: [],
        description: ''
      },
      frequencies: [
        ['ONCE', this.i18n.t('equipment_bookings.index.manage_modal.frequency_options.once')],
        ['DAILY', this.i18n.t('equipment_bookings.index.manage_modal.frequency_options.daily')],
        ['WEEKLY', this.i18n.t('equipment_bookings.index.manage_modal.frequency_options.weekly')],
        ['MONTHLY', this.i18n.t('equipment_bookings.index.manage_modal.frequency_options.monthly')],
        ['CUSTOM', this.i18n.t('equipment_bookings.index.manage_modal.frequency_options.custom')]
      ],
      customFrequencyUnits: [
        ['DAILY', this.i18n.t('equipment_bookings.index.manage_modal.custom_frequency_units.days')],
        ['WEEKLY', this.i18n.t('equipment_bookings.index.manage_modal.custom_frequency_units.weeks')],
        ['MONTHLY', this.i18n.t('equipment_bookings.index.manage_modal.custom_frequency_units.months')],
        ['YEARLY', this.i18n.t('equipment_bookings.index.manage_modal.custom_frequency_units.years')]
      ],
      descriptionMaxLength: 1000
    }
  },
  created() {
    this.teamId = document.body.dataset.currentTeamId;

    if (this.existedEvent) {
      this.event = { ...this.event, ...this.existedEvent };
      this.restoreRecurrence();
    }

    if (!this.event.description) this.event.description = '';

    this.event.repository_row_ids = [...(this.event.repository_row_ids || [])];
    this.initialRowIds = [...this.event.repository_row_ids];

    if (!this.event.start_at && !this.event.end_at) {
      this.setDefaultDates();
    }
  },
  mounted() {
    this.$nextTick(() => {
      this.$refs.eventNameInput.focus();
    });
  },
  computed: {
    notValidDates() {
      if (this.event.full_day) {
        return new Date(this.event.start_at).setHours(0,0,0,0) > new Date(this.event.end_at).setHours(0,0,0,0);
      }

      return new Date(this.event.start_at) >= new Date(this.event.end_at);
    },
    isCustomFrequency() {
      return this.event.frequency === 'CUSTOM';
    },
    validInterval() {
      return !this.isCustomFrequency || this.isPositiveInteger(this.event.interval);
    },
    validRepeatCount() {
      return !this.isCustomFrequency ||
             this.event.repeat_mode !== 'occurrences' ||
             this.isPositiveInteger(this.event.repeat_count);
    },
    validRepeatUntil() {
      if (!this.isCustomFrequency || this.event.repeat_mode !== 'end_date') return true;
      if (!this.event.repeat_until || !this.event.start_at) return !!this.event.repeat_until;

      return this.dayNumber(this.event.repeat_until) >= this.dayNumber(this.event.start_at);
    },
    validRecurrence() {
      return this.validInterval && this.validRepeatCount && this.validRepeatUntil;
    },
    descriptionTooLong() {
      return (this.event.description || '').length > this.descriptionMaxLength;
    },
    disabled() {
      return this.event.event_name.length === 0 ||
             this.descriptionTooLong ||
             !(this.event.repository_row_ids && this.event.repository_row_ids.length > 0) ||
             this.creating ||
             !this.event.start_at ||
             !this.event.end_at ||
             this.notValidDates ||
             !this.validRecurrence;
    },
    repositoryRowsUrl() {
      return rows_list_team_repositories_path(this.teamId, { active: true, repository_id: this.repositoryId });
    },
    usersUrl() {
      const params = { repository_id: this.repositoryId };

      if (!this.event.id) {
        params.mode = 'repository_only';
      }

      return assigned_users_equipment_bookings_path(params);
    },
    calendarEventsUrl() {
      return calendar_events_path();
    },
    calendarEventUrl() {
      if (!this.event.id) return null;

      return calendar_event_path(this.event.id);
    },
    usersRenderer() {
      return usersRenderer;
    }
  },
  components: {
    SelectDropdown,
    DateTimePicker,
    RepositoryRowSelector,
    TinymceEditor,
    RecurringScopeModal,
    OverlapWarningModal,
    SendUpdateModal
  },
  mixins: [modalMixin],
  methods: {
    pad(n) {
      return n.toString().padStart(2, '0');
    },
    todayString() {
      const now = new Date();
      return `${now.getFullYear()}-${this.pad(now.getMonth() + 1)}-${this.pad(now.getDate())}`;
    },
    isPositiveInteger(value) {
      return Number.isInteger(value) && value >= 1;
    },
    dayNumber(value) {
      const [year, month, day] = String(value).split(/[ T]/)[0].split('-').map(Number);
      return year * 10000 + month * 100 + day;
    },
    restoreRecurrence() {
      this.event.frequency = this.event.frequency || 'ONCE';
      this.event.interval = this.event.interval || 1;
      this.event.interval_unit = this.event.interval_unit || 'MONTHLY';

      if (this.event.frequency === 'CUSTOM') {
        if (this.event.repeat_count) this.event.repeat_mode = 'occurrences';
        else if (this.event.repeat_until) this.event.repeat_mode = 'end_date';
        else this.event.repeat_mode = 'infinite';
      }

      this.event.repeat_count = this.event.repeat_count || 1;
      this.event.repeat_until = this.event.repeat_until ? String(this.event.repeat_until).split('T')[0] : this.todayString();
    },
    setDefaultDates() {
      // i need for now set next avaialble hour and 0 minutes and seconds

      const now = new Date();
      now.setMinutes(0);
      now.setSeconds(0);
      const from = new Date(now.getTime() + 60 * 60 * 1000);
      const to = new Date(from.getTime() + 60 * 60 * 1000);

      const formatDateTime = (date) => {
        const pad = (n) => n.toString().padStart(2, '0');
        return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())} ${pad(date.getHours())}:${pad(date.getMinutes())}`;
      };

      this.event.start_at = formatDateTime(from);
      this.event.end_at = formatDateTime(to);
    },
    preparePayload() {
      const params = {
        name: this.event.event_name,
        subject_ids: this.event.repository_row_ids,
        subject_type: 'RepositoryRow',
        event_type: this.event.event_type,
        event_sub_type: this.event.event_sub_type,
        full_day: this.event.full_day,
        user_ids: this.event.users,
        description: this.event.description,
        frequency: this.event.frequency,
        interval: null,
        interval_unit: null,
        repeat_count: null,
        repeat_until: null
      };

      if (this.isCustomFrequency) {
        params.interval = this.event.interval;
        params.interval_unit = this.event.interval_unit;
        if (this.event.repeat_mode === 'occurrences') params.repeat_count = this.event.repeat_count;
        if (this.event.repeat_mode === 'end_date') params.repeat_until = this.event.repeat_until;
      }

      if (this.event.full_day) {
        params.start_date = this.event.start_at;
        params.end_date = this.event.end_at;
      } else {
        params.start_datetime = this.event.start_at;
        params.end_datetime = this.event.end_at;
      }

      return params;
    },
    updateEvent() {
      if (this.creating) return;

      if (this.event.recurring) {
        this.showRecurringScopeModal = true;
        return;
      }

      this.checkUpdateOverlaps(this.preparePayload());
    },
    onRecurringScopeConfirm(scope) {
      this.showRecurringScopeModal = false;
      this.checkUpdateOverlaps({
        ...this.preparePayload(),
        scope,
        occurrence_start_at: this.event.occurrence_start_at
      });
    },
    checkUpdateOverlaps(payload) {
      this.checkOverlaps(
        check_update_overlaps_calendar_event_path(this.event.id),
        payload,
        () => this.askSendUpdate(payload)
      );
    },
    // Last step before saving an edit: ask whether to notify the people on the event, unless the editor is alone on it
    askSendUpdate(payload) {
      if (!hasOtherPeople(this.event.users)) {
        this.submitUpdate({ ...payload, notify: false });
        return;
      }

      this.pendingUpdatePayload = payload;
      this.showSendUpdateModal = true;
    },
    onSendUpdate(notify) {
      const payload = this.pendingUpdatePayload;

      this.showSendUpdateModal = false;
      this.pendingUpdatePayload = null;
      this.submitUpdate({ ...payload, notify });
    },
    onSendUpdateBack() {
      if (!this.showSendUpdateModal) return;

      // back to the edit modal with the changes kept, nothing is saved
      this.showSendUpdateModal = false;
      this.pendingUpdatePayload = null;
      this.creating = false;
    },
    checkOverlaps(url, payload, submit) {
      if (this.creating) return;

      this.creating = true;

      axios.post(url, payload)
        .then((response) => {
          const items = response.data.data || [];

          if (items.length === 0) {
            submit();
            return;
          }

          this.overlapItems = items;
          this.pendingSubmit = submit;
          this.showOverlapModal = true;
        })
        .catch((error) => {
          this.creating = false;
          this.flashError(error);
        });
    },
    onOverlapConfirm() {
      const submit = this.pendingSubmit;

      this.showOverlapModal = false;
      this.pendingSubmit = null;
      submit();
    },
    onOverlapClose() {
      if (!this.showOverlapModal) return;

      this.showOverlapModal = false;
      this.pendingSubmit = null;
      this.creating = false;
    },
    flashError(error) {
      HelperModule.flashAlertMsg(error.response?.data?.errors || this.i18n.t('errors.general'), 'danger');
    },
    submitUpdate(payload) {
      this.creating = true;

      axios.patch(this.calendarEventUrl, payload)
        .then(() => {
          this.$emit('event:updated');
        })
        .catch((error) => {
          this.flashError(error);
        })
        .finally(() => {
          this.creating = false;
        });
    },
    createEvent() {
      const payload = this.preparePayload();

      this.checkOverlaps(check_create_overlaps_calendar_events_path(), payload, () => this.submitCreate(payload));
    },
    submitCreate(payload) {
      this.creating = true;

      axios.post(this.calendarEventsUrl, payload)
        .then(() => {
          this.$emit('event:created');
        })
        .catch((error) => {
          this.flashError(error);
        })
        .finally(() => {
          this.creating = false;
        });
    }
  }
};
</script>
