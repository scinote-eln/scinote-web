import { createApp } from 'vue/dist/vue.esm-bundler.js';
import AdditionalSettingsToggle from '../../../vue/shared/additional_settings_toggle.vue';
import { mountWithTurbolinks } from '../helpers/turbolinks.js';

const app = createApp({
  data() {
    return {
      off: false,
      on: true,
      unique: true,
      uniqueMode: 'case_sensitive'
    };
  }
});
app.component('AdditionalSettingsToggle', AdditionalSettingsToggle);
mountWithTurbolinks(app, '#additional-settings-toggle-demo');
