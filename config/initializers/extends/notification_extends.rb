# frozen_string_literal: true

class NotificationExtends
  NOTIFICATIONS_TYPES = {
    designate_user_to_my_module_activity: {
      code: 13,
      recipients_module: :DesignateToMyModuleRecipients
    },
    undesignate_user_from_my_module_activity: {
      code: 14,
      recipients_module: :DesignateToMyModuleRecipients
    },
    my_module_due_date_reminder: {
      recipients_module: :MyModuleDesignatedRecipients
    },
    projects_due_date_reminder: {
      recipients_module: :DueDateRecipients
    },
    experiments_due_date_reminder: {
      recipients_module: :DueDateRecipients
    },
    add_comment_to_module_activity: {
      code: 35,
      recipients_module: :MyModuleDesignatedRecipients
    },
    edit_module_comment_activity: {
      code: 36,
      recipients_module: :MyModuleDesignatedRecipients
    },
    delete_module_comment_activity: {
      code: 37,
      recipients_module: :MyModuleDesignatedRecipients
    },
    add_comment_to_step_activity: {
      code: 17,
      recipients_module: :MyModuleDesignatedRecipients
    },
    edit_step_comment_activity: {
      code: 38,
      recipients_module: :MyModuleDesignatedRecipients
    },
    delete_step_comment_activity: {
      code: 39,
      recipients_module: :MyModuleDesignatedRecipients
    },
    add_comment_to_result_activity: {
      code: 24,
      recipients_module: :MyModuleDesignatedRecipients
    },
    edit_result_comment_activity: {
      code: 40,
      recipients_module: :MyModuleDesignatedRecipients
    },
    delete_result_comment_activity: {
      code: 41,
      recipients_module: :MyModuleDesignatedRecipients
    },
    assign_user_to_project_activity: {
      code: 5,
      recipients_module: :AssignedRecipients
    },
    unassign_user_from_project_activity: {
      code: 7,
      recipients_module: :AssignedRecipients
    },
    project_access_changed_all_team_members_activity: {
      code: 241,
      recipients_module: :AssignedGroupRecipients
    },
    project_grant_access_to_all_team_members_activity: {
      code: 242,
      recipients_module: :AssignedGroupRecipients
    },
    project_remove_access_from_all_team_members_activity: {
      code: 243,
      recipients_module: :AssignedGroupRecipients
    },
    change_user_role_on_project_activity: {
      code: 6,
      recipients_module: :AssignedRecipients
    },
    change_user_role_on_experiment_activity: {
      code: 165,
      recipients_module: :AssignedRecipients
    },
    change_user_role_on_my_module_activity: {
      code: 166,
      recipients_module: :AssignedRecipients
    },
    item_low_stock_reminder: {
      recipients_module: :RepositoryItemRecipients
    },
    item_date_reminder: {
      recipients_module: :RepositoryItemRecipients
    },
    smart_annotation_added: {
      recipients_module: :DirectRecipient
    },
    invite_user_to_team: {
      code: 92,
      recipients_module: :DirectRecipient
    },
    remove_user_from_team: {
      code: 93,
      recipients_module: :DirectRecipient
    },
    change_users_role_on_team_activity: {
      code: 94,
      recipients_module: :UserChangedRecipient
    },
    add_group_user_member_activity: {
      code: 382,
      recipients_module: :AssignedRecipients
    },
    remove_group_user_member_activity: {
      code: 383,
      recipients_module: :AssignedRecipients
    },
    project_access_granted_user_group_activity: {
      code: 390,
      recipients_module: :AssignedUserGroupRecipients
    },
    project_access_changed_user_group_activity: {
      code: 391,
      recipients_module: :AssignedUserGroupRecipients
    },
    project_access_revoked_user_group_activity: {
      code: 392,
      recipients_module: :AssignedUserGroupRecipients
    },
    experiment_access_changed_user_group_activity: {
      code: 393,
      recipients_module: :AssignedUserGroupRecipients
    },
    my_module_access_changed_user_group_activity: {
      code: 394,
      recipients_module: :AssignedUserGroupRecipients
    },
    delivery: {
      recipients_module: :DirectRecipient
    },
    equipment_booking_reminder: {
      recipients_module: :CalendarEventReminderRecipients
    },
    calendar_event_created_activity: {
      code: 493,
      recipients_module: :CalendarEventParticipantRecipients
    },
    create_recurring_booking_event_activity: {
      code: 532,
      recipients_module: :CalendarEventParticipantRecipients
    },
    calendar_event_updated_activity: {
      code: 494,
      recipients_module: :CalendarEventParticipantRecipients
    },
    update_booking_event_occurrence_activity: {
      code: 533,
      recipients_module: :CalendarEventParticipantRecipients
    },
    update_following_booking_events_activity: {
      code: 534,
      recipients_module: :CalendarEventParticipantRecipients
    },
    update_booking_event_series_activity: {
      code: 535,
      recipients_module: :CalendarEventParticipantRecipients
    },
    calendar_event_deleted_activity: {
      code: 495,
      recipients_module: :CalendarEventParticipantRecipients
    },
    delete_booking_event_occurrence_activity: {
      code: 536,
      recipients_module: :CalendarEventParticipantRecipients
    },
    delete_following_booking_events_activity: {
      code: 537,
      recipients_module: :CalendarEventParticipantRecipients
    },
    delete_booking_event_series_activity: {
      code: 538,
      recipients_module: :CalendarEventParticipantRecipients
    },
    calendar_event_participant_created_activity: {
      code: 496,
      recipients_module: :CreatedCalendarEventRecipient
    },
    add_user_to_booking_event_occurrence_activity: {
      code: 539,
      recipients_module: :CreatedCalendarEventRecipient
    },
    add_user_to_following_booking_events_activity: {
      code: 540,
      recipients_module: :CreatedCalendarEventRecipient
    },
    add_user_to_booking_event_series_activity: {
      code: 541,
      recipients_module: :CreatedCalendarEventRecipient
    }
  }

  NOTIFICATIONS_GROUPS = {
    my_module: {
      my_module_designation: %I[
        designate_user_to_my_module_activity
        undesignate_user_from_my_module_activity
      ],
      my_module_due_date: %I[
        my_module_due_date_reminder
      ],
      my_module_comments: %I[
        add_comment_to_module_activity
        edit_module_comment_activity
        delete_module_comment_activity
        add_comment_to_step_activity
        edit_step_comment_activity
        delete_step_comment_activity
        add_comment_to_result_activity
        edit_result_comment_activity
        delete_result_comment_activity
      ]
    },
    project_experiment: {
      project_experiment_access: %I[
        assign_user_to_project_activity
        unassign_user_from_project_activity
        project_grant_access_to_all_team_members_activity
        project_remove_access_from_all_team_members_activity
        project_access_granted_user_group_activity
        project_access_revoked_user_group_activity
      ],
      project_experiment_role_change: %I[
        change_user_role_on_project_activity
        change_user_role_on_experiment_activity
        change_user_role_on_my_module_activity
        project_access_changed_all_team_members_activity
        project_access_changed_user_group_activity
        experiment_access_changed_user_group_activity
        my_module_access_changed_user_group_activity
      ],
      project_due_date: %I[
        projects_due_date_reminder
      ],
      experiment_due_date: %I[
        experiments_due_date_reminder
      ]
    },
    repository: {
      repository_stock: %I[
        item_low_stock_reminder
      ],
      repository_date_reminder: %I[
        item_date_reminder
      ],
      equipment_scheduling: %I[
        equipment_booking_reminder
        calendar_event_created_activity
        create_recurring_booking_event_activity
        calendar_event_updated_activity
        update_booking_event_occurrence_activity
        update_following_booking_events_activity
        update_booking_event_series_activity
        calendar_event_deleted_activity
        delete_booking_event_occurrence_activity
        delete_following_booking_events_activity
        delete_booking_event_series_activity
        calendar_event_participant_created_activity
        add_user_to_booking_event_occurrence_activity
        add_user_to_following_booking_events_activity
        add_user_to_booking_event_series_activity
      ]
    },
    other: {
      other_smart_annotation: %I[
        smart_annotation_added
      ],
      other_team_invitation: %I[
        invite_user_to_team
        remove_user_from_team
        change_users_role_on_team_activity
      ],
      other_user_group_member: %I[
        add_group_user_member_activity
        remove_group_user_member_activity
      ],
      always_on: %I[
        delivery
      ]
    }
  }
end
