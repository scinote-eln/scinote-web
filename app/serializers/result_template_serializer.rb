# frozen_string_literal: true

class ResultTemplateSerializer < ResultBaseSerializer
  attributes :protocol_id, :lock_enabled, :attachments_locked

  def elements
    object.all_elements.map do |element|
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

  def lock_enabled
    Protocol.content_locking_enabled?
  end

  def collapsed
    result_template_states = current_user.user_settings.find_by(key: 'result_template_states')&.value || {}
    result_template_states[object.id.to_s] == true
  end

  def urls
    url_list = {
      elements_url: elements_protocol_result_template_path(object.protocol, object),
      attachments_url: assets_protocol_result_template_path(object.protocol, object)
    }

    if can_manage_result?(object)
      url_list.merge!({
                         update_url: protocol_result_template_path(object.protocol, object),
                         create_table_url: result_tables_path(object),
                         create_text_url: result_texts_path(object),
                         update_asset_view_mode_url: update_asset_view_mode_protocol_result_template_path(object.protocol,
                                                                                                          object),
                         update_view_state_url: update_view_state_protocol_result_template_path(object.protocol, object),
                         direct_upload_url: rails_direct_uploads_url,
                         upload_attachment_url: upload_attachment_protocol_result_template_path(object.protocol, object),
                         reorder_elements_url: reorder_protocol_result_template_result_template_orderable_elements_path(
                           object.protocol, object
                         )
                       })
    end

    url_list[:create_form_response_url] = result_form_responses_path(object) if Form.forms_enabled? && can_create_result_form_responses?(object)

    url_list[:delete_url] = protocol_result_template_path(object.protocol, object) if can_delete_result?(object)
    if can_create_result_templates?(object.protocol)
      url_list[:duplicate_url] =
        duplicate_protocol_result_template_url(object.protocol, object)
    end

    url_list
  end

  def open_vector_editor_context
    if can_manage_result?(object)
      {
        new_sequence_asset_url: new_gene_sequence_asset_url(parent_type: 'ResultTemplate', parent_id: object.id),
        icon: image_path('icon_small/sequence-editor.svg')
      }
    end
  end
end
