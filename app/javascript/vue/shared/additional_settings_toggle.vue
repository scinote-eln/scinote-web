<template>
  <div class="sci-additional-settings-toggle">
    <div class="sci-additional-settings-toggle-header">
      <label :for="switchId" class="sci-additional-settings-toggle-title">{{ title }}</label>
      <span class="sci-toggle-checkbox-container">
        <input
          :id="switchId"
          type="checkbox"
          role="switch"
          class="sci-toggle-checkbox"
          :checked="modelValue"
          :aria-checked="modelValue ? 'true' : 'false'"
          :aria-controls="showStack() ? stackId : null"
          data-e2e="e2e-TG-additionalSettingsToggle-switch"
          @change="onChange"
        />
        <span class="sci-toggle-checkbox-label"></span>
      </span>
    </div>
    <Transition
      name="sci-additional-settings-toggle-stack"
      @enter="expand"
      @after-enter="resetSize"
      @leave="collapse"
      @after-leave="resetSize"
    >
      <div v-if="showStack()" :id="stackId" class="sci-additional-settings-toggle-stack">
        <div class="sci-additional-settings-toggle-stack-content">
          <slot></slot>
        </div>
      </div>
    </Transition>
  </div>
</template>

<script>
// Title + switch + stack. Off: collapsed to the header. On: the stack appears below it.
//
// Usage: put the additional settings between the tags. They are the default slot and show in
// the stack, one under the other with an 8px gap, only while the switch is on.
//
//   <AdditionalSettingsToggle v-model="uniqueEntries" :title="i18n.t('...title')">
//     <div class="flex items-center gap-3">
//       <div class="sci-radio-container">
//         <input type="radio" id="mode-a" class="sci-radio" value="a" v-model="mode">
//         <span class="sci-radio-label"></span>
//       </div>
//       <label for="mode-a" class="sci-label">Option A</label>
//     </div>
//     <!-- more rows -->
//   </AdditionalSettingsToggle>
//
// - v-model (Boolean): the switch; save it with the rest of the form. The switch always shows
//   modelValue, so a parent can refuse a change (e.g. a cancelled confirm) by not updating it.
// - title (String): the setting's name; it also labels the switch for screen readers.
// - The screen using the component owns the slot content and its values, including what
//   happens to them when the switch is turned off (clear or keep).
// - With no slot content (or only v-if'd-away content), the panel is just the title and switch.
//
// Shown on /qa_tools/design_elements (Additional settings toggle).
import { Comment, Text } from 'vue';

function hasVisibleContent(vnodes) {
  return (vnodes || []).some((vnode) => {
    if (vnode.type === Comment) return false;
    if (vnode.type === Text) return vnode.children.trim() !== '';
    if (Array.isArray(vnode.children) && typeof vnode.type === 'symbol') {
      return hasVisibleContent(vnode.children); // fragments, e.g. v-for
    }
    return true;
  });
}

export default {
  name: 'AdditionalSettingsToggle',
  props: {
    title: {
      type: String,
      required: true
    },
    modelValue: {
      type: Boolean,
      default: false
    }
  },
  emits: ['update:modelValue'],
  data() {
    // Random per instance: a module counter or useId() would repeat across separately mounted packs.
    return { uid: Math.random().toString(36).slice(2, 10) };
  },
  computed: {
    switchId() {
      return `sci-additional-settings-toggle-${this.uid}`;
    },
    stackId() {
      return `${this.switchId}-stack`;
    }
  },
  methods: {
    // A method, not a computed: slots aren't reactive, so a cached value could go stale.
    showStack() {
      return this.modelValue && hasVisibleContent(this.$slots.default?.());
    },
    onChange(event) {
      this.$emit('update:modelValue', event.target.checked);
      // Snap back to modelValue; if the parent accepts the change, the re-render sets it again.
      event.target.checked = this.modelValue;
    },
    // The stack slides open/closed: its height goes between 0 and its content height, with a
    // fade. Timing lives in the CSS (.sci-additional-settings-toggle-stack-enter/leave-active).
    expand(el) {
      el.style.height = '0px';
      el.style.opacity = '0';
      el.getBoundingClientRect(); // apply the start state before animating
      el.style.height = `${el.scrollHeight}px`;
      el.style.opacity = '1';
    },
    collapse(el) {
      // Start from the current height, so closing mid-opening doesn't snap to full height first.
      el.style.height = `${el.getBoundingClientRect().height}px`;
      el.getBoundingClientRect();
      el.style.height = '0px';
      el.style.opacity = '0';
    },
    resetSize(el) {
      el.style.height = '';
      el.style.opacity = '';
    }
  }
};
</script>
