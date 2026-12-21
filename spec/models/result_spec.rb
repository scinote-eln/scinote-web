# frozen_string_literal: true

require 'rails_helper'

describe Result, type: :model do
  let(:result) { build :result }

  it 'is valid' do
    expect(result).to be_valid
  end

  it 'should be of class Result' do
    expect(subject.class).to eq Result
  end

  describe 'Database table' do
    it { should have_db_column :name }
    it { should have_db_column :my_module_id }
    it { should have_db_column :user_id }
    it { should have_db_column :created_at }
    it { should have_db_column :updated_at }
    it { should have_db_column :archived }
    it { should have_db_column :archived_on }
    it { should have_db_column :last_modified_by_id }
    it { should have_db_column :archived_by_id }
    it { should have_db_column :restored_by_id }
    it { should have_db_column :restored_on }
  end

  describe 'Relations' do
    it { should belong_to :user }
    it { should belong_to :my_module }
    it { should belong_to(:archived_by).class_name('User').optional }
    it { should belong_to(:last_modified_by).class_name('User').optional }
    it { should belong_to(:restored_by).class_name('User').optional }
    it { should have_many :result_assets }
    it { should have_many :assets }
    it { should have_many :result_tables }
    it { should have_many :tables }
    it { should have_many :result_texts }
    it { should have_many :result_comments }
    it { should have_many :report_elements }
    it { should have_many :step_results }
    it { should have_many :steps }
    it { should have_many(:form_responses).dependent(:destroy) }
  end

  describe 'Validations' do
    it do
      should validate_length_of(:name).is_at_most(Constants::NAME_MAX_LENGTH)
    end
  end

  context 'with forms' do
    let(:user) { create :user }
    let(:result) { create :result, user: user }
    let(:form) { create :form, created_by: user }
    let(:form_field) { create :form_field, form: form, created_by: user, data: { 'type' => 'TextField' } }
    let!(:form_response) do
      create :form_response, form: form, created_by: user, parent: result, step_orderable_element: nil
    end
    let!(:result_text) { create :result_text, result: result }
    let!(:result_table) { create :result_table, result: result }
    let!(:archived_form_response) do
      create :form_response, form: form, created_by: user, parent: result, step_orderable_element: nil
    end

    before do
      create :result_orderable_element, result: result, orderable: form_response, position: 0
      create :result_orderable_element, result: result, orderable: result_text, position: 1
      create :result_orderable_element, result: result, orderable: result_table, position: 2
      create :result_orderable_element, result: result, orderable: archived_form_response, position: 3
      archived_form_response.archive!(user)
    end

    describe '#active_elements_ordered' do
      it 'includes active forms sorted by their element position' do
        elements = result.active_elements_ordered

        expect(elements).to eq [form_response, result_text, result_table.table]
        expect(elements.map(&:position)).to eq [0, 1, 2]
      end
    end

    describe '#active_elements' do
      it 'includes active forms but not archived ones' do
        expect(result.active_elements).to contain_exactly(result_text, result_table.table, form_response)
      end
    end

    describe '#all_elements' do
      it 'includes active and archived forms' do
        expect(result.all_elements)
          .to contain_exactly(result_text, result_table.table, form_response, archived_form_response)
      end
    end

    describe '#archived_elements' do
      it 'lists archived forms' do
        expect(result.archived_elements).to eq [archived_form_response]
      end
    end

    describe '#has_archived_element?' do
      it 'is true when only a form is archived' do
        expect(result.has_archived_element?).to be true
      end

      it 'is false once the archived form is restored' do
        archived_form_response.reload.restore!(user)

        expect(result.has_archived_element?).to be false
      end
    end

    describe '.archived_or_having_archived' do
      it 'includes a result whose only archived element is a form' do
        clean_result = create :result, user: user
        clean_form_response = create :form_response, form: form, created_by: user, parent: clean_result,
                                                     step_orderable_element: nil
        create :result_orderable_element, result: clean_result, orderable: clean_form_response, position: 0

        scoped = described_class.archived_or_having_archived.where(id: [result.id, clean_result.id])

        expect(scoped).to eq [result]
      end
    end

    describe '#duplicate' do
      before do
        form_response.create_value!(user, form_field, 'filled in')
        form_response.submit!(user)
        form_response.update!(locked: true)
      end

      it 'copies active forms as pending responses without values, keeping lock and position' do
        new_result = result.duplicate(result.my_module, user)

        copy = new_result.form_responses.sole
        expect(copy).to have_attributes(form_id: form.id, status: 'pending', locked: true, submitted_by_id: nil,
                                        submitted_at: nil, created_by_id: user.id)
        expect(copy.form_field_values).to be_empty
        expect(copy.result_orderable_element).to have_attributes(result_id: new_result.id, position: 0)
        expect(new_result.active_elements_ordered.map(&:class)).to eq [FormResponse, ResultText, Table]
      end

      it 'does not copy archived forms' do
        new_result = result.duplicate(result.my_module, user)

        expect(new_result.form_responses.archived).to be_empty
        expect(new_result.form_responses.count).to eq 1
      end

      it 'keeps the original form response submitted with its values' do
        result.duplicate(result.my_module, user)

        expect(form_response.reload).to be_status_submitted
        expect(form_response.form_field_values.map(&:value)).to eq ['filled in']
        expect(result.form_responses.count).to eq 2
      end
    end
  end

  describe '.search' do
    let(:user) { create :user }
    let(:experiment) { create :experiment, user: user }
    let(:my_module) { create :my_module, experiment: experiment }
    let(:form) do
      create :form, team: experiment.project.team, created_by: user, name: 'Quokka intake', description: 'Intake sheet'
    end
    let(:form_field) do
      create :form_field, form: form, created_by: user, name: 'Platypus origin', description: 'Where it came from',
                          data: { 'type' => 'TextField' }
    end
    let!(:result) { create :result, my_module: my_module, user: user, name: 'Plain result' }
    let!(:form_response) do
      create :form_response, form: form, created_by: user, parent: result, step_orderable_element: nil
    end

    before do
      create :result_orderable_element, result: result, orderable: form_response, position: 0
      form_response.create_value!(user, form_field, 'wombatvalue')
    end

    def search(query, include_archived: false)
      described_class.search(user, include_archived, query, user.teams)
    end

    it 'finds a result by a form field value' do
      expect(search('wombatvalue')).to eq [result]
    end

    it 'finds a result by the form name' do
      expect(search('quokka')).to eq [result]
    end

    it 'finds a result by a form field name' do
      expect(search('platypus')).to eq [result]
    end

    it 'does not find the result for text that is in none of its elements' do
      expect(search('echidna')).to be_empty
    end

    context 'when the form is archived' do
      before { form_response.reload.archive!(user) }

      it 'excludes the result unless archived content is included' do
        expect(search('wombatvalue')).to be_empty
        expect(search('quokka')).to be_empty
        expect(search('platypus')).to be_empty
        expect(search('wombatvalue', include_archived: true)).to eq [result]
        expect(search('quokka', include_archived: true)).to eq [result]
      end
    end
  end
end
