# frozen_string_literal: true

class InvalidStatusError < StandardError; end

class FormResponse < ApplicationRecord
  include Discard::Model
  include ObservableModel
  include ArchivableModel

  default_scope -> { kept }

  belongs_to :form
  belongs_to :created_by, class_name: 'User'
  belongs_to :submitted_by, class_name: 'User', optional: true
  belongs_to :archived_by, class_name: 'User', optional: true
  belongs_to :restored_by, class_name: 'User', optional: true
  belongs_to :parent, polymorphic: true, inverse_of: :form_responses

  has_one :step_orderable_element, as: :orderable, dependent: :destroy
  has_one :result_orderable_element, as: :orderable, inverse_of: :orderable, dependent: :destroy

  enum :status, { pending: 0, submitted: 1, locked: 2 }, prefix: true

  has_many :form_field_values, dependent: :destroy

  belongs_to :previous_form_response,
             -> { unscope(where: :discarded_at) },
             class_name: 'FormResponse',
             inverse_of: :next_form_response,
             optional: true,
             dependent: :destroy

  has_one  :next_form_response,
           class_name: 'FormResponse',
           foreign_key: 'previous_form_response_id',
           inverse_of: :previous_form_response,
           dependent: :destroy

  after_save :manage_orderable_element_on_archive, if: -> { saved_change_to_archived? }

  def step
    return step_orderable_element&.step if step_orderable_element.present?

    parent if parent.is_a?(Step)
  end

  def result
    return result_orderable_element&.result if result_orderable_element.present?

    parent if parent.is_a?(ResultBase)
  end

  def create_value!(created_by, form_field, value, not_applicable: false)
    ActiveRecord::Base.transaction(requires_new: true) do
      current_form_field_value = form_field_values.where(latest: true).last

      form_field_values.where(form_field: form_field).find_each do |form_field_value|
        form_field_value.update!(latest: false)
      end

      new_form_field_value = "Form#{form_field.data['type']}Value".constantize.new(
        form_field: form_field,
        form_response: self,
        # these can change if the form_response is reset, as submitted_by will be kept the same, but created_by will change
        created_by: created_by,
        submitted_by: created_by,
        submitted_at: DateTime.current,
        not_applicable: not_applicable
      )

      # for RepositoryRowsField we need to directly set previous data to the new value,
      # before save, to perserve existing repository row snapshots
      new_form_field_value.data = current_form_field_value&.data if form_field.data['type'] == 'RepositoryRowsField'

      new_form_field_value.update!(value: value)

      new_form_field_value
    end
  end

  def submit!(user)
    update!(
      status: :submitted,
      submitted_by: user,
      submitted_at: DateTime.current
    )
  end

  def reset!(user)
    raise InvalidStatusError, 'Cannot reset form that has not been submitted yet!' if status != 'submitted'

    ActiveRecord::Base.transaction(requires_new: true) do
      new_form_response = dup
      new_form_response.update!(status: 'pending', created_by: user, previous_form_response: self)

      form_field_values.latest.find_each do |form_field_value|
        form_field_value.dup.update!(form_response: new_form_response, created_by: user)
      end

      # if attached to step or result, reattach new form response

      discard

      step_orderable_element&.update!(orderable: new_form_response)
      result_orderable_element&.update!(orderable: new_form_response)

      protocol = case parent
                 when Step then parent.protocol
                 when Result then parent.my_module.protocol
                 end

      protocol&.report_templates&.each do |report_template|
        ProtocolReportTemplates::TagService.new(protocol).replace_form_response_tags(report_template, self, new_form_response)
        report_template.save!
        report_template.generate_preview!
      end

      new_form_response
    end
  end

  def duplicate(parent, user, position = nil, skip_lock: false)
    ActiveRecord::Base.transaction do
      new_form_response = FormResponse.create!(
        status: :pending,
        form_id: form_id,
        discarded_at: nil,
        submitted_by: nil,
        created_by_id: user.id,
        parent: parent,
        locked: (skip_lock ? false : locked)
      )

      orderable_elements = parent.is_a?(ResultBase) ? parent.result_orderable_elements : parent.step_orderable_elements
      orderable_elements.create!(
        position: position || parent.next_element_position,
        orderable: new_form_response
      )

      new_form_response
    end
  end

  private

  # Override for ObservableModel
  def changed_by
    submitted_by || created_by
  end

  def manage_orderable_element_on_archive
    case parent
    when Step
      if archived?
        step_orderable_element&.destroy
      elsif step_orderable_element.blank?
        create_step_orderable_element!(step: step, position: step.next_element_position)
      end
    when ResultBase
      if archived?
        result_orderable_element&.destroy
      elsif result_orderable_element.blank?
        create_result_orderable_element!(result: result, position: result.next_element_position)
      end
    end
  end
end
