# frozen_string_literal: true

module QaTools
  module DesignElementsHelper
    # The one ordered list that defines the design elements page.
    # To add a component: add its partial and one entry here. The page, the
    # contents sidebar and the anchors all come from this list.
    #
    # kind: 'CSS' (class in stylesheets/tailwind), 'Vue' (component in
    # vue/shared) or 'Token' (colours and icons).
    DESIGN_ELEMENT_SECTIONS = [
      { family: 'Foundations', items: [
        { name: 'Colors', kind: 'Token', code: 'sn-*', partial: 'colors' },
        { name: 'Icons', kind: 'Token', code: '.sn-icon', partial: 'icons' }
      ] },
      { family: 'Action', items: [
        { name: 'Button', kind: 'CSS', code: '.btn', partial: 'button' }
      ] },
      { family: 'Form', items: [
        { name: 'Checkbox', kind: 'CSS', code: '.sci-checkbox', partial: 'checkbox' },
        { name: 'Radio', kind: 'CSS', code: '.sci-radio', partial: 'radio' },
        { name: 'Toggle', kind: 'CSS', code: '.sci-toggle-checkbox', partial: 'toggle' },
        { name: 'Additional settings toggle', kind: 'Vue', code: 'additional_settings_toggle.vue', partial: 'additional_settings_toggle' },
        { name: 'Input field', kind: 'Vue', code: 'input_field.vue', partial: 'inputs' },
        { name: 'Title field', kind: 'Vue', code: 'input_title_field.vue', partial: 'input_title' },
        { name: 'Select', kind: 'Vue', code: 'select_dropdown.vue', partial: 'select' },
        { name: 'Date time picker', kind: 'Vue', code: 'date_time_picker.vue', partial: 'datepicker' }
      ] },
      { family: 'Feedback', items: [
        { name: 'Toast', kind: 'CSS', code: '.sci-toast', partial: 'toast' },
        { name: 'Miscellaneous', kind: 'CSS', code: '.sci-loader', partial: 'misc' }
      ] },
      { family: 'Navigation', items: [
        { name: 'Breadcrumbs', kind: 'Vue', code: 'breadcrumbs.vue', partial: 'breadcrumbs' },
        { name: 'Tabs', kind: 'CSS', code: '.tab-group', partial: 'tabs' },
        { name: 'Pill tab group', kind: 'Vue', code: 'pill_tab_group.vue', partial: 'pill_tab_group' }
      ] },
      { family: 'Overlay', items: [
        { name: 'Modals', kind: 'Vue', code: 'modal_mixin.js', partial: 'modals' }
      ] },
      { family: 'Data display', items: [
        { name: 'Tags', kind: 'CSS', code: '.sci-tag', partial: 'tags' },
        { name: 'Table', kind: 'Vue', code: 'datatable/table.vue', partial: 'table' },
        { name: 'Charts', kind: 'Vue', code: 'ECharts', partial: 'charts' }
      ] }
    ].freeze

    # Anchors carry a prefix so they never clash with the ids the demos
    # mount their Vue apps on (#table, #charts, #modals, ...).
    def design_element_anchor(section)
      "de-#{section[:name].parameterize}"
    end

    def design_element_icons
      @design_element_icons ||=
        File.foreach(Rails.root.join('vendor/assets/stylesheets/sn-icon-font.css')).filter_map do |line|
          line[/sn-icon-([a-z0-9-]+):before/, 1]
        end
    end

    def design_element_colors
      @design_element_colors ||=
        File.foreach(Rails.root.join('config/tailwind.config.js')).filter_map do |line|
          match = line.match(/['"]?(sn-[a-z0-9-]+)['"]?\s*:\s*['"]?([#a-zA-Z0-9]+)['"]?/)
          { name: match[1], value: match[2] } if match && match[2].include?('#')
        end
    end
  end
end
