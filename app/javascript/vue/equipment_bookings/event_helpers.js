export const calendarsVariants = {
  calibration: {
    colorName: 'calibration',
    lightColors: {
      main: '#E9A845',
      container: '#fff0d2',
      onContainer: '#4a2b00'
    }
  },
  maintenance: {
    colorName: 'maintenance',
    lightColors: {
      main: '#DF3562',
      container: '#ffe0e8',
      onContainer: '#4d0017'
    }
  },
  usage: {
    colorName: 'usage',
    lightColors: {
      main: '#3B99FD',
      container: '#d2e7ff',
      onContainer: '#002859'
    }
  },
  no_type: {
    colorName: 'no_type',
    lightColors: {
      main: '#6F2DC1',
      container: '#f0d2ff',
      onContainer: '#2b004a'
    }
  }
};

const EVENT_TYPE_LABEL_KEYS = {
  calibration: 'calibration',
  maintenance: 'maintenance',
  usage: 'usage',
  no_type: 'other'
};

export function eventSubTypeKey(subType) {
  return calendarsVariants[subType] ? subType : 'no_type';
}

export function eventSubTypeColor(subType) {
  return calendarsVariants[eventSubTypeKey(subType)].lightColors.main;
}

export function eventSubTypeLabel(i18n, subType) {
  return i18n.t(`equipment_bookings.index.sidebar.event_types.${EVENT_TYPE_LABEL_KEYS[eventSubTypeKey(subType)]}`);
}

function rawDateToString(date) {
  return date.toString().replace('T', ' ').substring(0, 16);
}

export function eventToFormData(event) {
  const { attributes } = event;

  return {
    id: attributes.calendar_event_id,
    event_name: attributes.name,
    start_at: rawDateToString(attributes.start_at_string),
    end_at: rawDateToString(attributes.end_at_string),
    recurring: attributes.recurring,
    recurring_event_id: attributes.recurring_event_id,
    occurrence_start_at: attributes.occurrence_start_at,
    event_type: attributes.event_type,
    full_day: attributes.full_day,
    users: attributes.users.map((user) => user.id),
    repository_row_ids: attributes.subjects.map((row) => row.id),
    event_sub_type: attributes.event_sub_type,
    description: attributes.description || '',
    frequency: attributes.frequency,
    interval: attributes.interval,
    interval_unit: attributes.interval_unit,
    repeat_count: attributes.repeat_count,
    repeat_until: attributes.repeat_until
  };
}

function currentUserId() {
  return parseInt(document.querySelector('meta[name="current-user-id"]')?.getAttribute('content'), 10);
}

// The "Send an update?" modal is skipped when nobody but the editor is on the event
export function hasOtherPeople(userIds) {
  const editorId = currentUserId();

  return (userIds || []).some((id) => Number(id) !== editorId);
}
