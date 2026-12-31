<template>
  <div>
    <div v-if="canManage" :title="mandatoryErrorTitle" class="relative">
      <SelectDropdown
        class="h-10 flex w-full"
        :options="options"
        :borderless="!params.inSidebar"
        :clearable="true"
        :labelRenderer="optionRenderer"
        :optionRenderer="optionRenderer"
        :error="showError"
        size="sm"
        :value="statusValue"
        @change="changeValue"
        @close="touch"
      />
      <MandatoryError :show="showError" :inline="!!params.inSidebar" />
    </div>
    <div v-else-if="selectedOption">
      <div ref="container" class="flex items-center gap-1">
        <span>{{ selectedOption[1] }}</span>
      </div>
    </div>
  </div>
</template>

<script>
import twemoji from 'twemoji';
import SelectDropdown from '../../../shared/select_dropdown.vue';
import MandatoryError from './shared/mandatory_error.vue';
import mandatoryCellMixin from './mixins/mandatory_cell.js';
import optionRenderer from './option_renderer/status.vue';

export default {
  name: 'StatusValue',
  props: {
    params: {
      required: true
    }
  },
  mixins: [mandatoryCellMixin],
  components: {
    MandatoryError,
    SelectDropdown,
    optionRenderer
  },
  computed: {
    isEmpty() {
      return this.statusValue === null || this.statusValue === undefined;
    },
    options() {
      return this.params.colDef.cellRendererParams.columnItems.map(item => ([
        item.id, item.label, { icon: item.icon }
      ]));
    },
    selectedOption() {
      return this.options.find(option => option[0] === this.statusValue);
    },
    optionRenderer() {
      return optionRenderer;
    },
    canManage() {
      return this.params?.data?.permissions?.manage || false;
    }
  },
  created() {
    this.statusValue = this.params?.value?.value?.id;
  },
  mounted() {
    this.renderEmoji();
  },
  data: () => ({
    statusValue: null
  }),
  methods: {
    renderEmoji() {
      twemoji.size = '24x24';
      twemoji.base = '/images/twemoji/';
      if (this.$refs.container) {
        twemoji.parse(this.$refs.container);
      }
    },
    changeValue(newValue) {
      this.statusValue = newValue;
      if (this.blockedByMandatory()) return;

      this.params.dtComponent.$emit(
        'updateCell',
        this.params.data,
        this.params.colDef,
        newValue
      );

      this.renderEmoji();
    }
  }
};
</script>
