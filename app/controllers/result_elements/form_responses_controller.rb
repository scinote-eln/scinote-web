# frozen_string_literal: true

module ResultElements
  class FormResponsesController < BaseController
    # rubocop:disable Rails/LexicallyScopedActionFilter
    before_action :check_manage_result_permissions, only: %i(create move_targets)
    before_action :check_forms_enabled, except: %i(destroy)
    before_action :load_form, only: :create
    before_action :load_form_response, except: :create
    before_action :check_manage_permissions, except: %i(create archive restore destroy submit reset move_targets lock unlock)
    before_action :check_archive_permissions, only: :archive
    before_action :check_restore_permissions, only: :restore
    before_action :check_lock_permissions, only: :lock
    before_action :check_unlock_permissions, only: :unlock
    before_action :check_delete_permissions, only: :destroy
    # rubocop:enable Rails/LexicallyScopedActionFilter

    def create
      render_403 and return unless can_create_result_form_responses?(@result)

      ActiveRecord::Base.transaction do
        @form_response = FormResponse.create!(form: @form, created_by: current_user, parent: @result)
        create_in_result!(@result, @form_response)
        log_result_activity(:form_added, { form: @form.id })
      end

      render json: ResultFormResponseSerializer.new(@form_response, scope: { user: current_user }).as_json
    rescue ActiveRecord::RecordInvalid
      head :unprocessable_content
    end

    def submit
      render_403 and return unless can_submit_form_response?(@form_response)

      @form_response.submit!(current_user)
      log_result_activity(:form_submitted, { form: @form_response.form.id })

      render json: ResultFormResponseSerializer.new(@form_response, scope: { user: current_user }).as_json
    end

    def reset
      render_403 and return unless can_reset_form_response?(@form_response)

      new_form_response = @form_response.reset!(current_user)
      log_result_activity(:form_reopened, { form: @form_response.form.id })

      render json: ResultFormResponseSerializer.new(new_form_response, scope: { user: current_user }).as_json
    end

    def move
      target = @parent.results.active.find_by(id: params[:target_id])
      return head(:conflict) unless target

      ActiveRecord::Base.transaction do
        @form_response.result_orderable_element.update!(result: target, position: target.next_element_position)
        @form_response.update!(parent: target)
        @result.normalize_elements_position

        model_key = @result.class.model_name.param_key
        log_result_activity(
          :form_moved,
          {
            form: @form_response.form.id,
            "#{model_key}_original": @result.id,
            "#{model_key}_destination": target.id
          }
        )
      end

      render json: ResultFormResponseSerializer.new(@form_response, scope: { user: current_user }).as_json
    rescue ActiveRecord::RecordInvalid => e
      render json: e.record.errors, status: :unprocessable_content
    end

    def destroy
      ActiveRecord::Base.transaction do
        if @form_response.destroy
          log_result_activity(:form_deleted, { form: @form_response.form.id })
          render json: {}, status: :ok
        else
          render json: { errors: @form_response.errors.full_messages }, status: :unprocessable_content
        end
      end
    end

    private

    def form_response_params
      params.permit(:form_id)
    end

    def load_form
      @form = Form.find_by(id: form_response_params[:form_id])

      render_404 unless @form && can_read_form?(@form)
    end

    def load_form_response
      @form_response = @result.form_responses.find_by(id: params[:id])
      return render_404 unless @form_response

      @element = @form_response
    end

    def check_forms_enabled
      render_404 unless Form.forms_enabled?
    end

    def check_manage_permissions
      render_403 unless can_manage_result_form_response?(@form_response)
    end

    def check_archive_permissions
      render_403 unless can_archive_result_form_response?(@form_response)
    end

    def check_restore_permissions
      render_403 unless can_restore_result_form_response?(@form_response)
    end

    def check_lock_permissions
      render_403 unless can_lock_result_form_response?(@form_response)
    end

    def check_unlock_permissions
      render_403 unless can_unlock_result_form_response?(@form_response)
    end

    def check_delete_permissions
      render_403 unless can_delete_result_form_response?(@form_response)
    end

    def content_block_type
      :form
    end

    def restore_response
      render json: { message: I18n.t('protocols.steps.modals.restore_modal.restore_form_response') }
    end

    def log_archive_activity
      log_result_activity(:form_archived, { form: @element.form.id })
    end

    def log_restore_activity
      log_result_activity(:form_restored, { form: @element.form.id })
    end
  end
end
