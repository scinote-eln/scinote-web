# frozen_string_literal: true

require 'rails_helper'

describe FormResponse, type: :model do
  let(:form_response) { build :form_response }

  it 'is valid' do
    expect(form_response).to be_valid
  end

  it 'should be of class form field' do
    expect(subject.class).to eq FormResponse
  end

  describe 'Database table' do
    it { should have_db_column :form_id }
    it { should have_db_column :created_by_id }
    it { should have_db_column :submitted_by_id }
    it { should have_db_column :status }
    it { should have_db_column :submitted_at }
    it { should have_db_column :discarded_at }
    it { should have_db_column :created_at }
    it { should have_db_column :updated_at }
  end

  describe 'Relations' do
    it { should belong_to(:form) }
    it { should belong_to(:created_by).class_name('User') }
    it { should belong_to(:submitted_by).class_name('User').optional }
    it { should have_one(:result_orderable_element).dependent(:destroy) }
  end

  context 'with a result parent' do
    let(:user) { create :user }
    let(:result) { create :result, user: user }
    let(:form) { create :form, created_by: user }
    let!(:result_text) { create :result_text, result: result }
    let!(:form_response) do
      create :form_response, form: form, created_by: user, parent: result, step_orderable_element: nil
    end
    let!(:result_table) { create :result_table, result: result }

    before do
      create :result_orderable_element, result: result, orderable: result_text, position: 0
      create :result_orderable_element, result: result, orderable: form_response, position: 1
      create :result_orderable_element, result: result, orderable: result_table, position: 2
    end

    def element_orderables(result)
      result.result_orderable_elements.order(:position).map(&:orderable)
    end

    describe '#result' do
      it 'stores the STI base class as parent type and resolves the result through its orderable element' do
        form_response.reload

        expect(form_response.parent_type).to eq 'ResultBase'
        expect(form_response.result).to eq result
        expect(form_response.step).to be_nil
        expect(result.form_responses).to eq [form_response]
      end

      it 'falls back to the result parent when the form has no orderable element' do
        form_response.result_orderable_element.destroy

        expect(form_response.reload.result_orderable_element).to be_nil
        expect(form_response.result).to eq result
      end

      it 'resolves a protocol template result' do
        result_template = create :result_template, user: user
        template_form_response = create :form_response, form: form, created_by: user, parent: result_template,
                                                        step_orderable_element: nil
        create :result_orderable_element, result: result_template, orderable: template_form_response, position: 0

        expect(template_form_response.reload.result).to eq result_template
        expect(template_form_response.result).to be_a ResultTemplate
        expect(template_form_response.step).to be_nil
      end

      it 'is nil for a form in a step' do
        step_form_response = create :form_response, form: form, created_by: user

        expect(step_form_response.result).to be_nil
        expect(step_form_response.step).to be_a Step
      end
    end

    describe '#reset!' do
      before { form_response.submit!(user) }

      it 'moves the result orderable element to the new pending response in the same position' do
        new_form_response = form_response.reset!(user)

        expect(new_form_response.reload).to be_status_pending
        expect(new_form_response.previous_form_response).to eq form_response
        expect(new_form_response.result_orderable_element).to have_attributes(result_id: result.id, position: 1)
        expect(new_form_response.result).to eq result
        expect(form_response.reload).to be_discarded
        expect(form_response.result_orderable_element).to be_nil
        expect(element_orderables(result)).to eq [result_text, new_form_response, result_table]
      end

      it 'points the report templates of the task protocol at the new response and refreshes their previews' do
        protocol = result.my_module.protocol
        report_template = ReportTemplate.create!(name: 'Template', subject: protocol)
        tag_service = instance_double(ProtocolReportTemplates::TagService, replace_form_response_tags: nil)
        allow(ProtocolReportTemplates::TagService).to receive(:new).with(protocol).and_return(tag_service)
        ActiveJob::Base.queue_adapter = :test

        new_form_response = nil
        expect { new_form_response = form_response.reset!(user) }
          .to have_enqueued_job(ReportTemplates::ReportTemplatePreviewJob).with(report_template.id)

        expect(tag_service).to have_received(:replace_form_response_tags).with(report_template, form_response, new_form_response)
      end
    end

    describe '#duplicate' do
      let(:target_result) { create :result, my_module: result.my_module, user: user }
      let(:form_field) { create :form_field, form: form, created_by: user, data: { 'type' => 'TextField' } }

      before do
        form_response.create_value!(user, form_field, 'original value')
        form_response.submit!(user)
        form_response.update!(locked: true)
      end

      it 'creates a pending copy without values and a result orderable element at the given position' do
        copy = form_response.duplicate(target_result, user, 4)

        expect(copy).to be_persisted
        expect(copy).to have_attributes(status: 'pending', form_id: form.id, created_by_id: user.id,
                                        submitted_by_id: nil, locked: true)
        expect(copy.parent).to eq target_result
        expect(copy.form_field_values).to be_empty
        expect(copy.step_orderable_element).to be_nil
        expect(copy.reload.result_orderable_element).to have_attributes(result_id: target_result.id, position: 4)
        expect(copy.result).to eq target_result
        expect(form_response.reload.form_field_values.map(&:value)).to eq ['original value']
      end

      it 'appends the copy after the last element when no position is given' do
        target_text = create :result_text, result: target_result
        create :result_orderable_element, result: target_result, orderable: target_text, position: 0

        copy = form_response.duplicate(target_result, user)

        expect(copy.reload.result_orderable_element.position).to eq 1
        expect(element_orderables(target_result)).to eq [target_text, copy]
      end

      it 'drops the lock when skip_lock is set' do
        copy = form_response.duplicate(target_result, user, skip_lock: true)

        expect(copy.locked).to be false
      end
    end

    describe 'archiving' do
      it 'removes the result orderable element on archive and appends a new one on restore' do
        form_response.archive!(user)

        expect(form_response.reload.result_orderable_element).to be_nil
        expect(element_orderables(result)).to eq [result_text, result_table]

        form_response.restore!(user)

        expect(form_response.reload.result_orderable_element).to have_attributes(result_id: result.id, position: 2)
        expect(element_orderables(result)).to eq [result_text, result_table, form_response]
      end
    end
  end
end
