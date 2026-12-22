# frozen_string_literal: true

require 'rails_helper'

describe MyModules::CopyContentJob, type: :job do
  let(:user) { create :user }
  let(:team) { create :team, created_by: user }
  let(:project) { create :project, team: team, created_by: user }
  let(:experiment) { create :experiment, project: project, created_by: user }
  let(:source_my_module) { create :my_module, experiment: experiment, created_by: user }
  let(:target_my_module) { create :my_module, experiment: experiment, created_by: user, provisioning_status: :in_progress }

  let!(:step) { create :step, protocol: source_my_module.protocol, user: user }
  let!(:result) { create :result, my_module: source_my_module, user: user, attachments_locked: true }
  let!(:unlinked_result) { create :result, my_module: source_my_module, user: user }
  let!(:archived_result) { create :result, :archived, my_module: source_my_module, user: user }

  let!(:locked_result_text) do
    result_text = create :result_text, result: result, locked: true
    create :result_orderable_element, result: result, orderable: result_text, position: 0
    result_text
  end
  let!(:unlocked_result_text) do
    result_text = create :result_text, result: result
    create :result_orderable_element, result: result, orderable: result_text, position: 1
    result_text
  end
  let!(:locked_table) do
    table = build :table, team: team, created_by: user, locked: true
    table.build_result_table(result: result)
    table.save!
    create :result_orderable_element, result: result, orderable: table.result_table, position: 2
    table
  end
  let!(:locked_asset) do
    asset = create :asset, team: team, locked: true
    create :result_asset, result: result, asset: asset
    asset
  end
  let!(:step_result) { create :step_result, step: step, result: result, created_by: user }

  let(:copied_result) { target_my_module.results.find_by(name: result.name) }

  def perform(copy_results:)
    described_class.perform_now(user.id, source_my_module.id, target_my_module.id, copy_results: copy_results)
    target_my_module.reload
  end

  it 'copies content, logs the clone activity and marks the target as done' do
    allow(Activities::CreateActivityService).to receive(:call)

    described_class.perform_now(user.id, source_my_module.id, target_my_module.id)

    expect(target_my_module.reload.provisioning_status).to eq 'done'
    expect(Activities::CreateActivityService).to have_received(:call).with(
      hash_including(activity_type: :clone_module, subject: target_my_module, owner: user)
    )
  end

  it 'skips the activity when skip_activities is set' do
    expect(Activities::CreateActivityService).not_to receive(:call)

    described_class.perform_now(user.id, source_my_module.id, target_my_module.id, skip_activities: true)

    expect(target_my_module.reload.provisioning_status).to eq 'done'
  end

  it 'marks the target as failed when copying raises' do
    allow_any_instance_of(MyModule).to receive(:copy_content).and_raise(StandardError, 'copy failed')

    described_class.perform_now(user.id, source_my_module.id, target_my_module.id)

    expect(target_my_module.reload.provisioning_status).to eq 'failed'
  end

  it 'does not raise when the target task no longer exists' do
    target_id = target_my_module.id
    target_my_module.destroy!

    expect { described_class.perform_now(user.id, source_my_module.id, target_id) }.not_to raise_error
  end

  context 'when copying hits a lock conflict' do
    include ActiveJob::TestHelper

    around do |example|
      adapter = ActiveJob::Base.queue_adapter
      ActiveJob::Base.queue_adapter = :test
      example.run
    ensure
      ActiveJob::Base.queue_adapter = adapter
    end

    let(:attempts) { [] }

    before do
      allow_any_instance_of(MyModule).to receive(:copy_content) do
        attempts << Time.current
        raise ActiveRecord::Deadlocked, 'deadlock detected'
      end
    end

    it 'schedules a retry and leaves the target in progress' do
      assert_enqueued_with(job: described_class, args: [user.id, source_my_module.id, target_my_module.id]) do
        described_class.perform_now(user.id, source_my_module.id, target_my_module.id)
      end

      expect(target_my_module.reload.provisioning_status).to eq 'in_progress'
    end

    it 'retries up to 5 attempts and then marks the target as failed' do
      perform_enqueued_jobs do
        described_class.perform_later(user.id, source_my_module.id, target_my_module.id)
      end

      expect(attempts.size).to eq 5
      expect(target_my_module.reload.provisioning_status).to eq 'failed'
    end

    it 'finishes the copy when a retry succeeds' do
      calls = 0
      allow_any_instance_of(MyModule).to receive(:copy_content).and_wrap_original do |original, *args, **kwargs|
        calls += 1
        original.call(*args, **kwargs)
        # first attempt deadlocks after copying everything, so the rollback must leave nothing behind
        raise ActiveRecord::Deadlocked, 'deadlock detected' if calls == 1
      end

      perform_enqueued_jobs do
        described_class.perform_later(user.id, source_my_module.id, target_my_module.id, copy_results: true)
      end

      target_my_module.reload
      expect(calls).to eq 2
      expect(target_my_module.provisioning_status).to eq 'done'
      expect(target_my_module.protocol.steps.pluck(:name)).to eq [step.name]
      expect(target_my_module.results.pluck(:name)).to contain_exactly(result.name, unlinked_result.name)
    end
  end

  describe 'touching' do
    it 'does not touch parent records while copying' do
      touching_disabled = nil
      allow_any_instance_of(MyModule).to receive(:copy_content).and_wrap_original do |original, *args, **kwargs|
        touching_disabled = [Experiment, Project, Team].all? { |klass| ActiveRecord::NoTouching.applied_to?(klass) }
        original.call(*args, **kwargs)
      end

      described_class.perform_now(user.id, source_my_module.id, target_my_module.id)

      expect(touching_disabled).to be true
    end

    it 'touches the experiment after the copy is committed' do
      target_my_module
      experiment.update_column(:updated_at, 1.day.ago)

      described_class.perform_now(user.id, source_my_module.id, target_my_module.id)

      expect(experiment.reload.updated_at).to be > 1.hour.ago
    end

    it 'keeps the target done when touching the experiment fails' do
      target_my_module
      allow_any_instance_of(Experiment).to receive(:touch).and_raise(ActiveRecord::Deadlocked, 'deadlock detected')

      expect { described_class.perform_now(user.id, source_my_module.id, target_my_module.id) }.not_to raise_error

      expect(target_my_module.reload.provisioning_status).to eq 'done'
      expect(target_my_module.protocol.steps.pluck(:name)).to eq [step.name]
    end
  end

  context 'when copy_results is false' do
    it 'copies the protocol without results' do
      perform(copy_results: false)

      expect(target_my_module.provisioning_status).to eq 'done'
      expect(target_my_module.protocol.steps.pluck(:name)).to eq [step.name]
      expect(target_my_module.results).to be_empty
    end
  end

  context 'when copy_results is true' do
    before { perform(copy_results: true) }

    it 'finishes provisioning' do
      expect(target_my_module.provisioning_status).to eq 'done'
    end

    it 'copies only active results' do
      expect(target_my_module.results.pluck(:name)).to contain_exactly(result.name, unlinked_result.name)
    end

    it 'copies result elements' do
      expect(copied_result.result_texts.pluck(:name)).to contain_exactly(locked_result_text.name, unlocked_result_text.name)
      expect(copied_result.tables.pluck(:name)).to eq [locked_table.name]
      expect(copied_result.assets.count).to eq 1
    end

    it 'copies locks on result and its elements' do
      expect(copied_result.attachments_locked).to be true
      expect(copied_result.result_texts.find_by(name: locked_result_text.name).locked).to be true
      expect(copied_result.result_texts.find_by(name: unlocked_result_text.name).locked).to be false
      expect(copied_result.tables.first.locked).to be true
      expect(copied_result.assets.first.locked).to be true
    end

    it 'links copied results to copied steps' do
      copied_step = target_my_module.protocol.steps.find_by(name: step.name)

      expect(copied_step.results).to eq [copied_result]
      expect(target_my_module.results.find_by(name: unlinked_result.name).steps).to be_empty
    end

    it 'keeps source step links intact' do
      expect(step.reload.results).to eq [result]
    end
  end
end
