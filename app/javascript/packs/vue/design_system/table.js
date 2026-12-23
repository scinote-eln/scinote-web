import { createApp } from 'vue/dist/vue.esm-bundler.js';
import DataTable from '../../../vue/shared/datatable/table.vue';
import DescriptionRenderer from '../../../vue/shared/datatable/renderers/description.vue';
import DateRenderer from '../../../vue/shared/datatable/renderers/date.vue';
import { mountWithTurbolinks } from '../helpers/turbolinks.js';

const NAME_MIN_LENGTH = 2;
const NameRenderer = {
  props: { params: { type: Object, required: true } },
  data() {
    return { name: this.params.data.name || '' };
  },
  computed: {
    isNew() {
      return !this.params.data.id;
    },
    isValid() {
      return this.name.trim().length >= NAME_MIN_LENGTH;
    }
  },
  watch: {
    name() {
      this.params.dtComponent.setTemplateValue(this.name, 'name', this.isValid);
    }
  },
  mounted() {
    if (this.isNew) this.$nextTick(() => this.$refs.input?.focus());
  },
  template: `
    <div v-if="!isNew" class="truncate">{{ params.data.name }}</div>
    <div v-else class="w-full h-10 flex items-center">
      <input ref="input" v-model="name" type="text" class="sci-table-input"
             :class="{ error: name.length > 0 && !isValid }" placeholder="Name (min. 2 characters)" />
    </div>
  `
};

const viewMode = new URLSearchParams(window.location.search).get('view_mode') === 'archived' ? 'archived' : 'active';

const app = createApp({
  data() {
    return {
      dataUrl: '/qa_tools/design_elements/test_table',
      actionsUrl: '/qa_tools/design_elements/actions_toolbar',
      activePageUrl: `${window.location.pathname}#de-table`,
      archivedPageUrl: `${window.location.pathname}?view_mode=archived#de-table`,
      currentViewMode: viewMode,
      reloadingTable: false,
      addingNewRow: false,
      newRowTemplate: {
        name: { value: '', isValid: false }
      }
    };
  },
  computed: {
    columnDefs() {
      return [
        {
          field: 'name',
          flex: 1,
          headerName: 'Name',
          sortable: true,
          cellRenderer: NameRenderer
        },
        {
          field: 'description',
          flex: 1,
          headerName: 'Description',
          sortable: true,
          cellRenderer: DescriptionRenderer
        },
        {
          field: 'date',
          flex: 1,
          headerName: 'Date',
          sortable: true,
          cellRenderer: DateRenderer,
          cellRendererParams: {
            placeholder: 'Add date',
            field: 'date',
            mode: 'datetime',
            emptyPlaceholder: 'No date',
            emitAction: 'updateDate'
          }
        }
      ];
    },
    viewRenders() {
      return [{ type: 'table' }, { type: 'cards' }];
    },
    toolbarActions() {
      return {
        left: [
          {
            name: 'demoCreate',
            label: 'New row',
            icon: 'sn-icon sn-icon-new-task',
            type: 'emit',
            buttonStyle: 'btn btn-primary'
          },
          {
            name: 'demoLight',
            label: 'Light button',
            icon: 'sn-icon sn-icon-edit',
            type: 'emit',
            buttonStyle: 'btn btn-light'
          },
          {
            name: 'demoImport',
            label: 'Import',
            icon: 'sn-icon sn-icon-import',
            type: 'menu',
            buttonStyle: 'btn btn-light',
            menuItems: [
              { emit: 'demoImportFile', text: 'From file' },
              { emit: 'demoImportUrl', text: 'From URL' }
            ]
          }
        ],
        right: []
      };
    },
    filters() {
      return [
        { key: 'query', type: 'Text' },
        { key: 'created_on', type: 'DateRange', label: 'Created on', mode: 'date' }
      ];
    }
  },
  methods: {
    notify(action, selectedRows = []) {
      const label = action.label || action.name;
      const suffix = selectedRows.length ? ` (${selectedRows.length} selected)` : '';
      window.HelperModule?.flashAlertMsg(`${label}${suffix}`, 'success');
    },
    createRow(template) {
      window.HelperModule?.flashAlertMsg(`Row "${template.name.value}" would be created`, 'success');
      this.addingNewRow = false;
    }
  }
});
app.component('DataTable', DataTable);
app.config.globalProperties.i18n = window.I18n;
mountWithTurbolinks(app, '#table');
