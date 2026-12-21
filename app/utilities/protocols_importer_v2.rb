# frozen_string_literal: true

class ProtocolsImporterV2
  include RenamingUtil

  def initialize(user, team)
    @user = user
    @team = team
  end

  def import_new_protocol(protocol_json)
    remove_empty_inputs(protocol_json)
    protocol = Protocol.new(
      name: protocol_json['name'],
      authors: protocol_json['authors'],
      protocol_type: :in_repository_draft,
      added_by: @user,
      team: @team
    )

    # Try to rename record
    rename_record(protocol, :name) if protocol.invalid?
    protocol_json['name'] = protocol.name
    # Okay, now save the protocol
    protocol.save!

    # Protocol is saved, populate it
    populate_protocol(protocol, protocol_json)

    protocol
  end

  def import_into_existing(protocol, protocol_json)
    # Firstly, destroy existing protocol's contents
    protocol.tiny_mce_assets.destroy_all
    protocol.destroy_contents
    protocol.reload

    # Alright, now populate the protocol
    populate_protocol(protocol, protocol_json)
    protocol.reload

    # Unlink the protocol
    protocol.unlink
    protocol
  end

  private

  def create_in_step!(step, new_orderable)
    new_orderable.save!
    step.step_orderable_elements.create!(
      position: step.next_element_position,
      orderable: new_orderable
    )
  end

  def create_in_result!(result, new_orderable)
    new_orderable.save!
    result.result_orderable_elements.create!(
      position: result.next_element_position,
      orderable: new_orderable
    )
  end

  def populate_protocol(protocol, protocol_json)
    protocol.reload
    protocol.description = populate_rte(protocol_json, protocol)
    protocol.name = protocol_json['name'].presence
    protocol.description_locked = protocol_json['description_locked'] if Protocol.content_locking_enabled? && protocol_json.key?('description_locked')
    protocol.save!
    step_pos = 0

    # Check if protocol has steps
    protocol_json['steps']&.values&.each do |step_json|
      step = Step.create!(
        name: step_json['name'],
        position: step_pos,
        completed: false,
        user: @user,
        last_modified_by: @user,
        protocol: protocol
      )

      step.save!
      step_pos += 1

      set_step_locks(step, step_json)

      step_json['stepElements']&.values&.each do |element_params|
        case element_params['type']
        when 'StepText'
          create_step_text(step, element_params['stepText'], element_params['locked'])
        when 'StepTable'
          create_step_table(step, element_params['elnTable'], element_params['locked'])
        when 'Checklist'
          create_checklist(step, element_params['checklist'], element_params['locked'])
        when 'FormResponse'
          create_form(step, element_params['form'], element_params['locked'])
        end
      end

      next unless step_json['assets']

      create_assets(step_json, step)
    end

    # Check if protocol has result templates
    protocol_json['resultTemplates']&.values&.each do |result_json|
      result_template = ResultTemplate.create!(
        name: result_json['name'],
        protocol: protocol,
        user: @user
      )

      set_result_locks(result_template, result_json)

      result_json['resultElements']&.values&.each do |element_params|
        case element_params['type']
        when 'ResultText'
          create_result_text(result_template, element_params['resultText'], element_params['locked'])
        when 'ResultTable'
          create_result_table(result_template, element_params['elnTable'], element_params['locked'])
        when 'FormResponse'
          create_result_form(result_template, element_params['form'], element_params['locked'])
        end
      end

      next unless result_json['assets']

      create_assets(result_json, result_template)
    end
  end

  def create_assets(json, parent)
    json['assets']&.values&.each do |asset_json|
      asset = Asset.new(
        created_by: @user,
        last_modified_by: @user,
        team: @team
      )

      case parent
      when Step
        asset.step = parent
      when ResultTemplate
        asset.result = parent
      end

      asset.attach_file_version(asset_json['signed_id'])
      asset.blob.update(metadata: JSON.parse(asset_json['fileMetadata'] || '{}').except('created_by_id'))

      if asset_json['preview_image'].present?
        asset.preview_image.attach(io: StringIO.new(Base64.decode64(asset_json.dig('preview_image', 'bytes'))),
                                   filename: asset_json.dig('preview_image', 'fileName'))
      end

      asset.save!
      asset.post_process_file
    end
  end

  def create_step_text(step, params, locked = nil)
    step_text = StepText.create!(
      step: step
    )

    step_text.update!(text: populate_rte(params, step_text), name: params[:name])

    create_in_step!(step, step_text)
    set_lock(step_text, locked)
  end

  def create_result_text(result, params, locked = nil)
    result_text = ResultText.create!(
      result: result
    )

    result_text.update!(text: populate_rte(params, result_text), name: params[:name])

    create_in_result!(result, result_text)
    set_lock(result_text, locked)
  end

  def create_step_table(step, params, locked = nil)
    step_table = StepTable.new(
      step: step,
      table: Table.new(
        name: params['name'],
        contents: Base64.decode64(params['contents']),
        metadata: table_metadata(params),
        created_by: @user,
        last_modified_by: @user,
        team: @team
      )
    )

    create_in_step!(step, step_table)
    set_lock(step_table.table, locked)
  end

  def create_result_table(result, params, locked = nil)
    result_table = ResultTable.new(
      result: result,
      table: Table.new(
        name: params['name'],
        contents: Base64.decode64(params['contents']),
        metadata: table_metadata(params),
        created_by: @user,
        last_modified_by: @user,
        team: @team
      )
    )

    create_in_result!(result, result_table)
    set_lock(result_table.table, locked)
  end

  def create_checklist(step, params, locked = nil)
    checklist = Checklist.new(
      name: params['name'],
      step: step,
      created_by: @user,
      last_modified_by: @user
    )

    create_in_step!(step, checklist)
    set_lock(checklist, locked)

    return unless params['items']

    item_pos = 0

    params['items'].each_value do |item_json|
      ChecklistItem.create!(
        text: item_json['text'],
        checked: false,
        position: item_pos,
        created_by: @user,
        last_modified_by: @user,
        checklist: checklist
      )
      item_pos += 1
    end
  end

  def create_form(step, params, locked = nil)
    form = @team.forms.readable_by_user(@user).published.find_by(id: params['id'])

    if form.present?
      form_response = FormResponse.create(form: form, created_by: @user, parent: step)

      create_in_step!(step, form_response)
      set_lock(form_response, locked)
    end
  end

  def create_result_form(result, params, locked = nil)
    form = @team.forms.readable_by_user(@user).published.find_by(id: params['id'])

    if form.present?
      form_response = FormResponse.create(form: form, created_by: @user, parent: result)

      create_in_result!(result, form_response)
      set_lock(form_response, locked)
    end
  end

  def remove_empty_inputs(obj)
    obj.each_key do |key|
      case obj[key]
      when ''
        obj[key] = nil
      when Hash
        # Recursive call
        remove_empty_inputs(obj[key])
      end
    end
  end

  # create tiny_mce assets and change the import tokens
  def populate_rte(params, object)
    description = params['description'] || params['contents']

    return description unless params['descriptionAssets']

    params['descriptionAssets'].each_value do |tiny_mce_img_json|
      tiny_mce_img = TinyMceAsset.new(
        object: object,
        team_id: @team.id,
        saved: true
      )
      tiny_mce_img.save!
      tiny_mce_img.image.attach(tiny_mce_img_json['signed_id'])
      tiny_mce_img.image.blob.update(metadata: JSON.parse(tiny_mce_img_json['fileMetadata'] || '{}'))

      description.gsub!(
        "data-mce-token=\"#{tiny_mce_img_json['tokenId']}\"",
        "data-mce-token=\"#{Base62.encode(tiny_mce_img.id)}\""
      ) || description.gsub!(
        "data-mce-token=\"#{Base62.encode(tiny_mce_img_json['tokenId'].to_i)}\"",
        "data-mce-token=\"#{Base62.encode(tiny_mce_img.id)}\""
      )
      description.gsub!('  ]]--&gt;', '')
    end
    description
  end

  def table_metadata(table)
    JSON.parse(table['metadata'].presence || '{}')
  end

  def set_step_locks(step, step_json)
    return unless Protocol.content_locking_enabled?

    updates = {}
    updates[:locked] = step_json['locked'] if step_json.key?('locked')
    updates[:attachments_locked] = step_json['attachments_locked'] if step_json.key?('attachments_locked')
    updates[:adding_items_allowed] = step_json['adding_items_allowed'] if step_json.key?('adding_items_allowed')

    step.update!(updates) if updates.any?
  end

  def set_result_locks(result, result_json)
    return unless Protocol.content_locking_enabled?

    updates = {}
    updates[:attachments_locked] = result_json['attachments_locked'] if result_json.key?('attachments_locked')

    result.update!(updates) if updates.any?
  end

  def set_lock(record, locked)
    return unless Protocol.content_locking_enabled?
    return if record.nil? || locked.nil?

    record.update!(locked: locked)
  end
end
