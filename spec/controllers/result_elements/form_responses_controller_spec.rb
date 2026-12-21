# frozen_string_literal: true

require 'rails_helper'

describe ResultElements::FormResponsesController, type: :controller do
  login_user

  before do
    allow(Form).to(receive(:forms_enabled?)).and_return(true)
  end

  def create_result_form_response(result)
    create :form_response, form: form, created_by: user, parent: result, step_orderable_element: nil
  end

  context 'with a task result' do
    include_context 'reference_project_structure', { record_deletion_enabled: true }

    let!(:form) { create :form, team: team, created_by: user }
    let!(:result) { create :result, my_module: my_module, user: user }
    let!(:other_result) { create :result, my_module: my_module, user: user, name: 'Other result' }
    let!(:form_response) { create_result_form_response(result) }
    let!(:result_text) { create :result_text, result: result }
    let!(:orderable_element) do
      create :result_orderable_element, result: result, orderable: form_response, position: 0
    end
    let!(:text_element) do
      create :result_orderable_element, result: result, orderable: result_text, position: 1
    end
    let(:params) { { result_id: result.id, id: form_response.id } }

    def downgrade_to_viewer
      UserAssignment.where(user: user, assignable: [my_module, experiment, project])
                    .update_all(user_role_id: viewer_role.id)
    end

    describe 'POST create' do
      let(:action) { post :create, params: { result_id: result.id, form_id: form.id }, format: :json }

      it 'adds a pending form response at the end of the result without logging an activity' do
        expect { action }.not_to change(Activity, :count)
        expect(response).to have_http_status(:ok)

        new_form_response = result.form_responses.find(response.parsed_body['id'])
        expect(new_form_response.parent_type).to eq 'ResultBase'
        expect(new_form_response.form).to eq form
        expect(new_form_response.created_by).to eq user
        expect(new_form_response).to be_status_pending
        expect(new_form_response.result_orderable_element.result_id).to eq result.id
        expect(new_form_response.result_orderable_element.position).to eq 2
        expect(result.result_orderable_elements.count).to eq 3
      end

      it 'renders the result form serializer' do
        action
        new_form_response = FormResponse.find(response.parsed_body['id'])
        body = response.parsed_body

        expect(body).to include('form_id' => form.id, 'parent_type' => 'result', 'in_repository' => false,
                                'position' => 2, 'type' => 'FormResponse',
                                'orderable_element_id' => new_form_response.result_orderable_element.id)
        expect(body).not_to have_key('step_orderable_element_id')
        expect(body['urls']).to include(
          'submit' => submit_result_form_response_path(result, new_form_response),
          'archive_url' => archive_result_form_response_path(result, new_form_response)
        )
      end

      it 'returns not found when forms are disabled' do
        allow(Form).to receive(:forms_enabled?).and_return(false)
        expect { action }.not_to change(FormResponse, :count)
        expect(response).to have_http_status(:not_found)
      end

      it 'returns not found for an unknown form' do
        expect { post :create, params: { result_id: result.id, form_id: 0 }, format: :json }
          .not_to change(FormResponse, :count)
        expect(response).to have_http_status(:not_found)
      end

      it 'is forbidden for viewers' do
        downgrade_to_viewer
        expect { action }.not_to change(FormResponse, :count)
        expect(response).to have_http_status(:forbidden)
      end

      it 'is forbidden when the user can manage results but cannot create form responses' do
        role = create :user_role, name: 'Result manager without forms',
                                  permissions: PredefinedRoles::OWNER_PERMISSIONS - [FormResponsePermissions::CREATE],
                                  created_by: user,
                                  last_modified_by: user
        UserAssignment.where(user: user, assignable: [my_module, experiment, project])
                      .update_all(user_role_id: role.id)

        expect { action }.not_to change(FormResponse, :count)
        expect(response).to have_http_status(:forbidden)
      end

      it 'is forbidden when the result is archived' do
        result.archive!(user)
        expect { action }.not_to change(FormResponse, :count)
        expect(response).to have_http_status(:forbidden)
      end
    end

    describe 'POST submit' do
      let(:action) { post :submit, params: params, format: :json }

      it 'submits the form' do
        action
        expect(response).to have_http_status(:ok)

        form_response.reload
        expect(form_response).to be_status_submitted
        expect(form_response.submitted_by).to eq user
        expect(form_response.submitted_at).to be_present
        expect(response.parsed_body).to include('id' => form_response.id, 'status' => 'submitted',
                                                'parent_type' => 'result')
      end

      it 'is forbidden when the result is archived' do
        result.archive!(user)
        action
        expect(response).to have_http_status(:forbidden)
        expect(form_response.reload).to be_status_pending
      end

      it 'is forbidden for viewers' do
        downgrade_to_viewer
        action
        expect(response).to have_http_status(:forbidden)
        expect(form_response.reload).to be_status_pending
      end

      it 'returns not found when forms are disabled' do
        allow(Form).to receive(:forms_enabled?).and_return(false)
        action
        expect(response).to have_http_status(:not_found)
        expect(form_response.reload).to be_status_pending
      end
    end

    describe 'POST reset' do
      let(:action) { post :reset, params: params, format: :json }

      context 'when the form is submitted' do
        before { form_response.submit!(user) }

        it 'replaces the form with a new pending response in the same orderable element' do
          expect { action }.to change(FormResponse.unscoped, :count).by(1)
          expect(response).to have_http_status(:ok)

          new_form_response = FormResponse.find(response.parsed_body['id'])
          expect(new_form_response.id).not_to eq form_response.id
          expect(new_form_response).to be_status_pending
          expect(new_form_response.created_by).to eq user
          expect(new_form_response.previous_form_response).to eq form_response
          expect(new_form_response.parent).to eq result
          expect(form_response.reload).to be_discarded

          expect(orderable_element.reload.orderable).to eq new_form_response
          expect(orderable_element.position).to eq 0
          expect(response.parsed_body['orderable_element_id']).to eq orderable_element.id
        end
      end

      it 'is forbidden while the form is still pending' do
        expect { action }.not_to change(FormResponse.unscoped, :count)
        expect(response).to have_http_status(:forbidden)
        expect(orderable_element.reload.orderable).to eq form_response
      end
    end

    describe 'GET move_targets' do
      it 'lists the other active results of the task' do
        create :result, :archived, my_module: my_module, user: user
        get :move_targets, params: params, format: :json
        expect(response).to have_http_status(:ok)
        expect(response.parsed_body['targets']).to eq [[other_result.id, other_result.name]]
      end

      it 'is forbidden for viewers' do
        downgrade_to_viewer
        get :move_targets, params: params, format: :json
        expect(response).to have_http_status(:forbidden)
      end
    end

    describe 'POST move' do
      let!(:target_text) { create :result_text, result: other_result }

      before do
        create :result_orderable_element, result: other_result, orderable: target_text, position: 0
      end

      it 'moves the form with its orderable element to the end of the target result' do
        post :move, params: params.merge(target_id: other_result.id), format: :json
        expect(response).to have_http_status(:ok)

        form_response.reload
        expect(form_response.parent).to eq other_result
        expect(form_response.parent_type).to eq 'ResultBase'
        expect(orderable_element.reload.result_id).to eq other_result.id
        expect(orderable_element.position).to eq 1
        expect(text_element.reload.position).to eq 0
        expect(response.parsed_body).to include('position' => 1, 'orderable_element_id' => orderable_element.id)
      end

      it 'returns conflict when the target result belongs to another task' do
        other_task = create :my_module, experiment: experiment, created_by: user
        foreign_result = create :result, my_module: other_task, user: user

        post :move, params: params.merge(target_id: foreign_result.id), format: :json
        expect(response).to have_http_status(:conflict)
        expect(form_response.reload.parent).to eq result
        expect(orderable_element.reload.result_id).to eq result.id
      end

      it 'returns conflict when the target result is archived' do
        archived_result = create :result, :archived, my_module: my_module, user: user

        post :move, params: params.merge(target_id: archived_result.id), format: :json
        expect(response).to have_http_status(:conflict)
        expect(form_response.reload.parent).to eq result
      end

      it 'returns conflict when the target result does not exist' do
        post :move, params: params.merge(target_id: 0), format: :json
        expect(response).to have_http_status(:conflict)
        expect(orderable_element.reload.result_id).to eq result.id
      end

      it 'is forbidden for viewers' do
        downgrade_to_viewer
        post :move, params: params.merge(target_id: other_result.id), format: :json
        expect(response).to have_http_status(:forbidden)
        expect(form_response.reload.parent).to eq result
      end
    end

    describe 'POST archive' do
      it 'archives the form, removes its orderable element and logs no activity' do
        expect { post :archive, params: params, format: :json }.not_to change(Activity, :count)
        expect(response).to have_http_status(:ok)

        form_response.reload
        expect(form_response).to be_archived
        expect(form_response.archived_by).to eq user
        expect(form_response.result_orderable_element).to be_nil
        expect(ResultOrderableElement.exists?(orderable_element.id)).to be false
        expect(text_element.reload.position).to eq 0
      end

      it 'is forbidden for viewers' do
        downgrade_to_viewer
        post :archive, params: params, format: :json
        expect(response).to have_http_status(:forbidden)
        expect(form_response.reload).not_to be_archived
        expect(ResultOrderableElement.exists?(orderable_element.id)).to be true
      end
    end

    describe 'POST restore' do
      before { form_response.archive!(user) }

      it 'restores the form and recreates its orderable element at the end of the result' do
        expect { post :restore, params: params, format: :json }.not_to change(Activity, :count)
        expect(response).to have_http_status(:ok)
        expect(response.parsed_body['message'])
          .to eq I18n.t('protocols.steps.modals.restore_modal.restore_form_response')

        form_response.reload
        expect(form_response).not_to be_archived
        expect(form_response.restored_by).to eq user
        expect(form_response.result_orderable_element.result_id).to eq result.id
        expect(form_response.result_orderable_element.position).to eq 1
      end

      it 'is forbidden for viewers' do
        downgrade_to_viewer
        post :restore, params: params, format: :json
        expect(response).to have_http_status(:forbidden)
        expect(form_response.reload).to be_archived
      end
    end

    describe 'DELETE destroy' do
      it 'is forbidden while the form is active' do
        delete :destroy, params: params, format: :json
        expect(response).to have_http_status(:forbidden)
        expect(FormResponse.exists?(form_response.id)).to be true
        expect(ResultOrderableElement.exists?(orderable_element.id)).to be true
      end

      context 'when the form is archived' do
        before { form_response.archive!(user) }

        it 'deletes the form' do
          delete :destroy, params: params, format: :json
          expect(response).to have_http_status(:ok)
          expect(response.parsed_body).to eq({})
          expect(FormResponse.unscoped.exists?(form_response.id)).to be false
        end

        it 'is forbidden when result deletion is disabled for the team' do
          allow(Team).to receive(:deletion_prevention_enabled?).and_return(true)
          team.update!(settings: team.settings.merge('result_deletion_enabled' => false))

          delete :destroy, params: params, format: :json
          expect(response).to have_http_status(:forbidden)
          expect(FormResponse.exists?(form_response.id)).to be true
        end
      end
    end

    describe 'POST lock' do
      it 'is forbidden because locking is template-only' do
        allow(Protocol).to receive(:content_locking_enabled?).and_return(true)
        post :lock, params: params, format: :json
        expect(response).to have_http_status(:forbidden)
        expect(form_response.reload.locked).to be false
      end
    end

    context 'when the form belongs to another result' do
      let!(:foreign_form_response) { create_result_form_response(other_result) }

      before do
        create :result_orderable_element, result: other_result, orderable: foreign_form_response, position: 0
      end

      it 'returns not found and leaves the form untouched' do
        post :archive, params: { result_id: result.id, id: foreign_form_response.id }, format: :json
        expect(response).to have_http_status(:not_found)
        expect(foreign_form_response.reload).not_to be_archived
      end

      it 'returns not found on submit and leaves the form pending' do
        post :submit, params: { result_id: result.id, id: foreign_form_response.id }, format: :json
        expect(response).to have_http_status(:not_found)
        expect(foreign_form_response.reload).to be_status_pending
      end
    end
  end

  context 'with a result template' do
    let!(:user) { subject.current_user }
    let!(:team) { create :team, :record_deletion_enabled, created_by: user }
    let!(:protocol) { create :protocol, :in_repository_draft, added_by: user, team: team }
    let!(:form) { create :form, team: team, created_by: user }
    let!(:result_template) { create :result_template, protocol: protocol, user: user }
    let!(:other_template) { create :result_template, protocol: protocol, user: user }
    let!(:form_response) { create_result_form_response(result_template) }
    let!(:orderable_element) do
      create :result_orderable_element, result: result_template, orderable: form_response, position: 0
    end
    let(:params) { { result_id: result_template.id, id: form_response.id } }

    describe 'POST create' do
      it 'adds a form response at the end of the template' do
        expect { post :create, params: { result_id: result_template.id, form_id: form.id }, format: :json }
          .not_to change(Activity, :count)
        expect(response).to have_http_status(:ok)

        new_form_response = result_template.form_responses.find(response.parsed_body['id'])
        expect(new_form_response.result).to eq result_template
        expect(new_form_response.result_orderable_element.position).to eq 1
        expect(response.parsed_body).to include('parent_type' => 'result', 'in_repository' => true, 'position' => 1)
        expect(response.parsed_body['urls']).to include(
          'delete_url' => result_form_response_path(result_template, new_form_response)
        )
        expect(response.parsed_body['urls']).not_to have_key('submit')
        expect(response.parsed_body['urls']).not_to have_key('archive_url')
      end
    end

    describe 'POST submit' do
      it 'is forbidden because template forms cannot be submitted' do
        post :submit, params: params, format: :json
        expect(response).to have_http_status(:forbidden)
        expect(form_response.reload).to be_status_pending
      end
    end

    describe 'POST move' do
      it 'moves the form to another template of the protocol' do
        post :move, params: params.merge(target_id: other_template.id), format: :json
        expect(response).to have_http_status(:ok)
        expect(form_response.reload.parent).to eq other_template
        expect(orderable_element.reload.result_id).to eq other_template.id
        expect(orderable_element.position).to eq 0
      end
    end

    describe 'POST archive' do
      it 'is forbidden because template forms cannot be archived' do
        post :archive, params: params, format: :json
        expect(response).to have_http_status(:forbidden)
        expect(form_response.reload).not_to be_archived
        expect(ResultOrderableElement.exists?(orderable_element.id)).to be true
      end
    end

    describe 'DELETE destroy' do
      it 'deletes the form and its orderable element directly' do
        expect { delete :destroy, params: params, format: :json }
          .to change(FormResponse, :count).by(-1)
          .and change(ResultOrderableElement, :count).by(-1)
        expect(response).to have_http_status(:ok)
        expect(FormResponse.unscoped.exists?(form_response.id)).to be false
      end
    end

    describe 'POST lock and unlock' do
      before do
        allow(Protocol).to receive(:content_locking_enabled?).and_return(true)
        allow(Activities::CreateActivityService).to receive(:call)
      end

      it 'locks the form without logging an activity' do
        post :lock, params: params, format: :json
        expect(response).to have_http_status(:ok)
        expect(form_response.reload.locked).to be true
        expect(Activities::CreateActivityService).not_to have_received(:call)
      end

      it 'unlocks the form without logging an activity' do
        form_response.update!(locked: true)
        post :unlock, params: params, format: :json
        expect(response).to have_http_status(:ok)
        expect(form_response.reload.locked).to be false
        expect(Activities::CreateActivityService).not_to have_received(:call)
      end

      it 'forbids locking when content locking is disabled' do
        allow(Protocol).to receive(:content_locking_enabled?).and_return(false)
        post :lock, params: params, format: :json
        expect(response).to have_http_status(:forbidden)
        expect(form_response.reload.locked).to be false
      end
    end
  end
end
