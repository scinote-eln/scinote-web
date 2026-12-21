# frozen_string_literal: true

require 'rails_helper'

describe ResultTemplate, type: :model do
  let(:result) { build :result_template }

  it 'is valid' do
    expect(result).to be_valid
  end

  it 'should be of class ResultTemplate' do
    expect(subject.class).to eq ResultTemplate
  end

  describe 'Database table' do
    it { should have_db_column :name }
    it { should have_db_column :protocol_id }
    it { should have_db_column :user_id }
    it { should have_db_column :created_at }
    it { should have_db_column :updated_at }
    it { should have_db_column :last_modified_by_id }
  end

  describe 'Relations' do
    it { should belong_to :user }
    it { should belong_to :protocol }
    it { should belong_to(:last_modified_by).class_name('User').optional }
    it { should have_many :result_assets }
    it { should have_many :assets }
    it { should have_many :result_tables }
    it { should have_many :tables }
    it { should have_many :result_texts }
    it { should have_many(:form_responses).dependent(:destroy) }
  end

  describe 'Validations' do
    it do
      should validate_length_of(:name).is_at_most(Constants::NAME_MAX_LENGTH)
    end
  end

  context 'with a form' do
    let(:user) { create :user }
    let(:team) { create :team, created_by: user }
    let(:protocol) { create :protocol, :in_repository_draft, team: team, added_by: user }
    let(:result) { create :result_template, protocol: protocol, user: user }
    let(:form) { create :form, team: team, created_by: user, name: 'Quokka intake', description: 'Intake sheet' }
    let!(:result_text) { create :result_text, result: result, name: 'Notes', text: 'Plain text' }
    let!(:form_response) do
      create :form_response, form: form, created_by: user, parent: result, step_orderable_element: nil, locked: true
    end

    before do
      create :result_orderable_element, result: result, orderable: result_text, position: 0
      create :result_orderable_element, result: result, orderable: form_response, position: 1
    end

    describe '#active_elements_ordered' do
      it 'includes the form after the text' do
        expect(result.active_elements_ordered).to eq [result_text, form_response]
      end
    end

    describe '#duplicate' do
      it 'copies the form into the target protocol as a pending locked response in the same position' do
        target_protocol = create :protocol, :in_repository_draft, team: team, added_by: user

        new_result = result.duplicate(target_protocol, user)
        copy = new_result.form_responses.sole

        expect(new_result).to be_a described_class
        expect(new_result.protocol).to eq target_protocol
        expect(copy).to have_attributes(form_id: form.id, status: 'pending', locked: true, created_by_id: user.id)
        expect(copy.result).to eq new_result
        expect(copy.result_orderable_element.position).to eq 1
      end
    end

    describe '.search' do
      it 'finds a template result by the form name' do
        expect(described_class.search(user, false, 'quokka', user.teams)).to eq [result]
      end

      it 'does not find the template result for text that is in none of its elements' do
        expect(described_class.search(user, false, 'echidna', user.teams)).to be_empty
      end
    end
  end
end
