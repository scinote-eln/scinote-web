<template>
  <span ref="root" @click="handleClick"><span :key="text"><template
    v-for="(token, index) in tokens"
    :key="index"
  ><a
    v-if="token.type === 'link'"
    :href="token.href"
    target="_blank"
    rel="noopener noreferrer"
    v-bind="{ [AUTOLINK_ATTRIBUTE]: 'true' }"
    class="text-sn-blue hover:underline"
  >{{ token.value }}</a><template v-else>{{ token.value }}</template></template></span></span>
</template>

<script>
import { autolinkTokens, isAutolinkClick, AUTOLINK_ATTRIBUTE } from './autolink.js';

// Renders plain text with http(s) URLs turned into links that open in a new tab, and smart annotations rendered.
// Smart annotation rendering replaces the inner span's innerHTML (dropping Vue listeners on the links),
// so link clicks are handled on the root span, which is never replaced.
export default {
  name: 'TextWithLinks',
  props: {
    text: { type: String, default: '' }
  },
  data: () => ({
    AUTOLINK_ATTRIBUTE
  }),
  computed: {
    tokens() {
      return autolinkTokens(this.text);
    }
  },
  watch: {
    text() {
      // the inner span is re-created (keyed by text), render smart annotations again
      this.$refs.root.classList.remove('sa-initialized');
      this.$nextTick(this.renderSmartAnnotations);
    }
  },
  mounted() {
    this.renderSmartAnnotations();
  },
  methods: {
    renderSmartAnnotations() {
      window.renderElementSmartAnnotations(this.$refs.root, 'span');
    },
    handleClick(e) {
      // let the link open in a new tab without opening modals or selecting table rows
      if (isAutolinkClick(e)) e.stopPropagation();
    }
  }
};
</script>
