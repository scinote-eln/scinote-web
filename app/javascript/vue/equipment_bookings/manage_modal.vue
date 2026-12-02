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
                :preSelectedRows="event.repository_row_id"
                :disableRowSelection="!!repositoryRowId"
                @change="event.repository_row_id = $event"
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
  </div>
</template>

<script>

import modalMixin from '../shared/modal_mixin';
import SelectDropdown from '../shared/select_dropdown.vue';
import RepositoryRowSelector from '../shared/repository_row_selector.vue';
import usersRenderer from '../shared/select_dropdown_renderers/user.vue';
import DateTimePicker from '../shared/date_time_picker.vue';
import TinymceEditor from '../shared/tinymce_editor.vue';
import axios from '../../packs/custom_axios.js';
import {
  rows_list_team_repositories_path,
  assigned_users_equipment_bookings_path,
  calendar_events_path,
  calendar_event_path
} from '../../routes.js';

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
    repositoryRowId: {
      type: Number,
      required: false
    }
  },
  data() {
    return {
      creating: false,
      teamId: null,
      eventTypes: [
        ['calibration', this.i18n.t('equipment_bookings.index.sidebar.event_types.calibration')],
        ['maintenance', this.i18n.t('equipment_bookings.index.sidebar.event_types.maintenance')],
        ['usage', this.i18n.t('equipment_bookings.index.sidebar.event_types.usage')],
        ['no_type', this.i18n.t('equipment_bookings.index.sidebar.event_types.other')]
      ],
      event: {
        event_name: '',
        repository_row_id: this.repositoryRowId,
        event_type: 'equipment_booking',
        event_sub_type: 'calibration',
        start_at: null,
        end_at: null,
        full_day: false,
        frequency: 'ONCE',
        users: [],
        description: ''
      },
      descriptionMaxLength: 1000
    }
  },
  created() {
    this.teamId = document.body.dataset.currentTeamId;

    if (this.existedEvent) {
      this.event = { ...this.existedEvent };
    }

    if (!this.event.description) this.event.description = '';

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
    descriptionTooLong() {
      return (this.event.description || '').length > this.descriptionMaxLength;
    },
    disabled() {
      return this.event.event_name.length === 0 ||
             this.descriptionTooLong ||
             !this.event.repository_row_id ||
             this.creating ||
             !this.event.start_at ||
             !this.event.end_at ||
             this.notValidDates;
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
    TinymceEditor
  },
  mixins: [modalMixin],
  methods: {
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
        subject_id: this.event.repository_row_id,
        subject_type: 'RepositoryRow',
        event_type: this.event.event_type,
        event_sub_type: this.event.event_sub_type,
        full_day: this.event.full_day,
        user_ids: this.event.users,
        description: this.event.description
      };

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

      this.creating = true;

      const payload = this.preparePayload();

      axios.patch(this.calendarEventUrl, payload)
        .then(() => {
          this.$emit('event:updated');
        })
        .finally(() => {
          this.creating = false;
        });
    },
    createEvent() {
      if (this.creating) return;

      this.creating = true;

      const payload = this.preparePayload();

      axios.post(this.calendarEventsUrl, payload)
        .then(() => {
          this.$emit('event:created');
        })
        .finally(() => {
          this.creating = false;
        });
    }
  }
};
</script>
