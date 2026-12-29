export default {
  template: `
    <div class="w-full grid items-center group gap-2 grid-cols-[auto_1.5rem]"
         :class="{'cursor-pointer': params.enableSorting}"
         :data-e2e="'e2e-CO-tableHeader-' + params.column.colId "
         @click="onSortRequested((activeSort == 'asc' ? 'desc' : 'asc'), $event)">
      <div class="flex items-center min-w-0">
        <div v-if="params.html" class="customHeaderLabel truncate" :title="params.displayName" v-html="params.html"></div>
        <div v-else class="customHeaderLabel truncate" :title="params.displayName">{{ params.displayName }}</div>
        <span v-if="mandatory" class="shrink-0 text-sn-alert-passion" data-e2e="e2e-TX-tableHeader-mandatory">*</span>
      </div>
      <div v-if="activeSort == 'asc'" class="customSortDownLabel text-sn-black" data-e2e="e2e-BT-tableHeader-sortedAsc">
        <i class="sn-icon sn-icon-sort-up"></i>
      </div>
      <div v-if="activeSort == 'desc'" class="customSortUpLabel text-sn-black" data-e2e="e2e-BT-tableHeader-sortedDesc">
        <i class="sn-icon sn-icon-sort-down"></i>
      </div>
      <div v-if="activeSort == null && params.enableSorting" class="text-sn-black tw-hidden group-hover:block" data-e2e="e2e-BT-tableHeader-sortUpDown">
        <i class="sn-icon sn-icon-sort"></i>
      </div>
    </div>
  `,
  data() {
    return {
      activeSort: null
    };
  },
  computed: {
    mandatory() {
      return !!this.params.isMandatory?.();
    }
  },
  mounted() {
    this.params.column.addEventListener('sortChanged', this.onSortChanged);
    this.onSortChanged();
  },
  methods: {
    onSortChanged() {
      this.activeSort = null;
      if (this.params.column.isSortAscending()) {
        this.activeSort = 'asc';
      } else if (this.params.column.isSortDescending()) {
        this.activeSort = 'desc';
      }
    },

    onSortRequested(order, event) {
      if (!this.params.enableSorting) return;

      this.params.setSort(order, event.shiftKey);
    }
  }
};
