# frozen_string_literal: true

FactoryBot.define do
  factory :calendar_event do
    team
    event_type { :equipment_booking }
    start_datetime { DateTime.now }
    end_datetime { DateTime.now + 1.days }
    association :created_by, factory: :user

    transient do
      subject { nil }
      subjects { [] }
    end

    after(:build) do |calendar_event, evaluator|
      next if calendar_event.calendar_event_subjects.any?

      subjects = evaluator.subjects.presence || [evaluator.subject || create(:repository_row)]
      subjects.each { |subject| calendar_event.calendar_event_subjects.build(subject: subject) }
    end

    trait :recurring do
      frequency { 'DAILY' }
    end
  end
end
