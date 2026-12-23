# frozen_string_literal: true

module MyModules
  class CopyContentJob < ApplicationJob
    RETRYABLE_ERRORS = [
      ActiveRecord::Deadlocked,
      ActiveRecord::LockWaitTimeout,
      ActiveRecord::SerializationFailure
    ].freeze

    retry_on(*RETRYABLE_ERRORS, wait: :polynomially_longer, attempts: 5) do |job, error|
      mark_as_failed(job.arguments[2], error)
    end

    def self.mark_as_failed(target_my_module_id, error)
      Rails.logger.error(
        "#{name}: copying content to MyModule##{target_my_module_id} failed: #{error.class}: #{error.message}\n" \
        "#{Array(error.backtrace).first(30).join("\n")}"
      )
      MyModule.find_by(id: target_my_module_id)&.update(provisioning_status: :failed)
    end

    def perform(user_id, source_my_module_id, target_my_module_id, skip_activities: false, copy_results: false)
      user = User.find(user_id)
      target_my_module = MyModule.find(target_my_module_id)

      ActiveRecord::Base.no_touching do
        MyModule.transaction do
          MyModule.find(source_my_module_id).copy_content(user, target_my_module, include_results: copy_results)
          create_copy_my_module_activity(user, source_my_module_id, target_my_module_id) unless skip_activities
          target_my_module.update!(provisioning_status: :done)
        end
      end

      # Do the touch outside of transaction to prevent deadlocks
      touch_parents(target_my_module)
    rescue *RETRYABLE_ERRORS
      raise
    rescue StandardError => e
      self.class.mark_as_failed(target_my_module_id, e)
    end

    private

    def touch_parents(my_module)
      my_module.experiment.touch
    rescue StandardError => e
      Rails.logger.warn(
        "#{self.class.name}: touching parents of MyModule##{my_module.id} failed: #{e.class}: #{e.message}"
      )
    end

    def create_copy_my_module_activity(user, my_module_original_id, my_module_new_id)
      my_module_new = MyModule.find(my_module_new_id)
      Activities::CreateActivityService
        .call(activity_type: :clone_module,
              owner: user,
              team: my_module_new.experiment.project.team,
              project: my_module_new.experiment.project,
              subject: my_module_new,
              message_items: { my_module_original: my_module_original_id,
                               my_module_new: my_module_new.id })
    end
  end
end
