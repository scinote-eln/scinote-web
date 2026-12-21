# frozen_string_literal: true

class ResultSerializer < ResultBaseSerializer
  attributes :my_module_id, :archived, :comments_count, :archived_by, :archived_on, :attachments_locked

  def elements
    elements = if object.archived?
                 object.all_elements
               elsif @instance_options[:view_mode] == 'archived'
                 object.archived_elements
               else
                 object.active_elements
               end

    elements.map do |element|
      case element
      when Table
        ResultTableSerializer.new(element, scope: { user: @instance_options[:user] }).as_json
      when ResultText
        ResultTextSerializer.new(element, scope: { user: @instance_options[:user] }).as_json
      when FormResponse
        ResultFormResponseSerializer.new(element, scope: { user: @instance_options[:user] }).as_json
      end
    end
  end

  def assets
    return object.assets if object.archived?

    view_mode = @instance_options[:view_mode]
    if view_mode == 'archived'
      object.assets.archived
    else
      object.assets.active
    end
  end

  def collapsed
    result_states = current_user.user_settings.find_by(key: 'result_states')&.value || {}
    result_states[object.id.to_s] == true
  end

  def name
    object.name
  end

  def archived
    object.archived?
  end

  def attachments_manageble
    if @instance_options[:view_mode] == 'archived'
      false
    else
      can_manage_result_attachments?(object)
    end
  end

  def comments_count
    object.comments.count
  end

  def archived_by
    object.archived_by.full_name if object.archived_by.present?
  end

  def archived_on
    I18n.l(object.archived_on, format: :full) if object.archived_on.present?
  end

  def urls
    view_mode = 'archived' if @instance_options[:view_mode]
    url_list = {
      elements_url: elements_my_module_result_path(object.my_module, object, view_mode: view_mode),
      attachments_url: assets_my_module_result_path(object.my_module, object, view_mode: view_mode)
    }

    if can_manage_result_attachments?(current_user, object)
      url_list[:direct_upload_url] = rails_direct_uploads_url
      url_list[:upload_attachment_url] = upload_attachment_my_module_result_path(object.my_module, object)
    end

    if can_manage_result?(object)
      url_list.merge!({
                         update_url: my_module_result_path(object.my_module, object),
                         create_table_url: result_tables_path(object),
                         create_text_url: result_texts_path(object),
                         update_asset_view_mode_url: update_asset_view_mode_my_module_result_path(object.my_module,
                                                                                                  object),
                         update_view_state_url: update_view_state_my_module_result_path(object.my_module, object),
                         reorder_elements_url: reorder_my_module_result_result_orderable_elements_path(
                           object.my_module, object
                         )
                       })
      if object.pinned?
        url_list[:unpin_url] = unpin_my_module_result_path(object.my_module, object)
      else
        url_list[:pin_url] = pin_my_module_result_path(object.my_module, object)
      end
    end

    url_list[:create_form_response_url] = result_form_responses_path(object) if Form.forms_enabled? && can_create_result_form_responses?(object)

    url_list[:archive_url] = archive_my_module_result_path(object.my_module, object) if can_archive_result?(object)
    url_list[:restore_url] = restore_my_module_result_path(object.my_module, object) if can_restore_result?(object)
    url_list[:delete_url] = my_module_result_path(object.my_module, object) if can_delete_result?(object)
    url_list[:duplicate_url] = duplicate_my_module_result_url(object.my_module, object) if can_create_results?(object.my_module)

    url_list
  end
end
