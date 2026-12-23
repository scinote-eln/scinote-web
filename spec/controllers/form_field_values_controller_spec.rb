# frozen_string_literal: true

require 'rails_helper'

describe FormFieldValuesController, type: :controller do
  login_user

  include_context 'reference_project_structure'

  let!(:form) { create(:form, team: team, created_by: user) }
  let!(:form_response) { create(:form_response, form: form, created_by: user) }
  let!(:form_field) { create(:form_field, form: form, created_by: user, data: { type: 'TextField' }) }

  before do
    allow(Form).to(receive(:forms_enabled?)).and_return(true)
  end

  describe 'POST create' do
    let(:action) { post :create, params: params, format: :json }
    let(:params) do
      {
        form_response_id: form_response.id,
        form_field_value: {
          form_field_id: form_field.id,
          value: 'Test value',
          not_applicable: false
        }
      }
    end

    context 'when user has permissions' do
      before { allow(controller).to receive(:can_submit_form_response?).and_return(true) }

      it 'creates a form field value successfully' do
        expect { action }.to change(FormFieldValue, :count).by(1)
        expect(response).to have_http_status(:success)
        response_body = JSON.parse(response.body)
        expect(response_body['data']['attributes']['value']).to eq 'Test value'
        expect(response_body['data']['attributes']['form_field_id']).to eq form_field.id
      end
    end

    context 'when user lacks permissions' do
      before { allow(controller).to receive(:can_submit_form_response?).and_return(false) }

      it 'returns a forbidden response' do
        action
        expect(response).to have_http_status(:forbidden)
      end
    end

    context 'when invalid form_field_id is provided' do
      let(:params) do
        {
          form_response_id: form_response.id,
          form_field_value: {
            form_field_id: -1,
            value: 'Test value',
            not_applicable: false
          }
        }
      end

      it 'returns a not found response' do
        action
        expect(response).to have_http_status(:not_found)
      end
    end

    context 'when invalid form_response_id is provided' do
      let(:params) do
        {
          form_response_id: 0,
          form_field_value: {
            form_field_id: form_field.id,
            value: 'Test value',
            not_applicable: false
          }
        }
      end

      it 'returns a not found response' do
        action
        expect(response).to have_http_status(:not_found)
      end
    end

    context 'when missing value parameter' do
      let(:params) do
        {
          form_response_id: form_response.id,
          nothing: {}
        }
      end

      it 'raises a parameter missing error' do
        expect { action }.to raise_error(ActionController::ParameterMissing)
      end
    end

    context 'when the form is in a task result' do
      let!(:result) { create :result, my_module: my_module, user: user, name: 'Analysis result' }
      let!(:form_response) do
        create(:form_response, form: form, created_by: user, parent: result, step_orderable_element: nil)
      end
      let!(:form_field) do
        create(:form_field, form: form, created_by: user, name: 'Observations', data: { type: 'TextField' })
      end

      before do
        create :result_orderable_element, result: result, orderable: form_response, position: 0
        user.update!(current_team_id: team.id)
      end

      it 'creates the value and logs result_form_field_edited' do
        expect { action }.to change(Activity.where(type_of: :result_form_field_edited), :count).by(1)
        expect(response).to have_http_status(:success)

        activity = Activity.where(type_of: :result_form_field_edited).last
        expect(activity.owner).to eq user
        expect(activity.subject).to eq result
        expect(activity.project).to eq project
        expect(activity.message_items['form_field_name']).to eq 'Observations'
        expect(activity.message_items.dig('form', 'id')).to eq form.id
        expect(activity.message_items.dig('result', 'id')).to eq result.id
        expect(activity.message_items.dig('my_module', 'id')).to eq my_module.id
        expect(Activity.where(type_of: :task_step_form_field_edited)).to be_empty

        value = form_response.form_field_values.latest.find_by(form_field: form_field)
        expect(value).to be_a FormTextFieldValue
        expect(value.text).to eq 'Test value'
        expect(value.submitted_by).to eq user
        expect(response.parsed_body.dig('data', 'attributes', 'value')).to eq 'Test value'
      end

      it 'is forbidden when the result is archived' do
        result.archive!(user)
        expect { action }.not_to change(FormFieldValue, :count)
        expect(response).to have_http_status(:forbidden)
      end

      context 'when the text mentions a user' do
        let(:mentioned_user) { create :user }
        let(:params) do
          {
            form_response_id: form_response.id,
            form_field_value: {
              form_field_id: form_field.id,
              value: "Checked by [@Mentioned user~#{mentioned_user.id.base62_encode}]",
              not_applicable: false
            }
          }
        end

        it 'notifies the mentioned user with a title naming the result' do
          allow(GeneralNotification).to receive(:send_notifications)
          action
          expect(response).to have_http_status(:success)
          expect(GeneralNotification).to have_received(:send_notifications).with(
            hash_including(
              type: :smart_annotation_added,
              title: I18n.t('notifications.form_field_value_result_title',
                            user: user.full_name,
                            field: 'Observations',
                            result: 'Analysis result'),
              subject_id: form_response.id,
              subject_class: 'FormResponse',
              user_id: mentioned_user.id
            )
          )
        end
      end
    end
  end
end
