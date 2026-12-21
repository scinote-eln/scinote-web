# frozen_string_literal: true

class ResultFormResponseSerializer < StepFormResponseSerializer
  # step-only attribute, result forms expose orderable_element_id instead
  attribute :step_orderable_element_id, if: -> { false }
  attribute :orderable_element_id

  delegate :locked, to: :object

  def parent_type
    :result
  end

  def in_repository
    object.result.is_a?(ResultTemplate)
  end

  def position
    object.result_orderable_element&.position
  end

  def orderable_element_id
    object.result_orderable_element&.id
  end

  def urls
    user = scope[:user] || @instance_options[:user]
    result = object.result

    url_list = {}

    if Form.forms_enabled?
      if can_manage_result_form_response?(user, object)
        url_list[:move_url] = move_result_form_response_path(result, object)
        url_list[:move_targets_url] = move_targets_result_form_response_path(result, object)
      end

      if can_submit_form_response?(user, object)
        url_list[:add_value] = form_response_form_field_values_path(object)
        url_list[:submit] = submit_result_form_response_path(result, object)
      end

      url_list[:reset] = reset_result_form_response_path(result, object) if can_reset_form_response?(user, object)
      url_list[:restore_url] = restore_result_form_response_path(result, object) if can_restore_result_form_response?(user, object)
    end

    url_list[:delete_url] = result_form_response_path(result, object) if can_delete_result_form_response?(user, object)
    url_list[:archive_url] = archive_result_form_response_path(result, object) if can_archive_result_form_response?(user, object)
    url_list[:lock_url] = lock_result_form_response_path(result, object) if can_lock_result_form_response?(user, object)
    url_list[:unlock_url] = unlock_result_form_response_path(result, object) if can_unlock_result_form_response?(user, object)

    url_list
  end
end
