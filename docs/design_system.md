# Design system: the design elements page

The design elements page, `/qa_tools/design_elements`, is the catalogue of UI components that are built in code. It exists only in development, or when `ENABLE_QA_TOOLS=true`.

The page renders from one ordered list, `DESIGN_ELEMENT_SECTIONS` in `app/helpers/qa_tools/design_elements_helper.rb`. Each entry gives a component its place in the contents sidebar, its section header and its anchor. Anchors are `#de-` plus the kebab-case name (`#de-toast`, `#de-input-field`), so they never clash with the ids that the demos mount Vue on.

## Rules

- **Colours** come from the `sn-*` Tailwind colours (`config/tailwind.config.js`). Don't add hex values. If a colour has no `sn-*` name, raise it before building.
- **Icons** come from the SN icon font: `<i class="sn-icon sn-icon-<name>"></i>`. The Icons section lists every name.
- **Copy** in a demo is short, plain English. Strings that users see in the product go in `config/locales/en.yml`.
- **States.** A section shows every variant and state the component has: default, hover, focus, active, disabled, error and loading, as they apply. Use fixed demo content, not random content, so the page looks the same on every load.
- **Keyboard.** Every control can be reached with Tab, works with Enter or Space, and shows a visible focus.
- **Test hooks.** Every control gets a `data-e2e` attribute.
- **One component, one section.** Don't change an existing component's look while adding another one.

## Adding a CSS component

1. Add the styles in `app/assets/stylesheets/tailwind/<name>.css`, using `@apply` and `sn-*` colours.
2. Import the file in `app/assets/stylesheets/application.tailwind.css`.
3. Add the partial `app/views/qa_tools/design_elements/_<name>.html.erb`, which shows every variant and state. The section header supplies the title, so the partial starts with the demo.
4. Add one entry to `DESIGN_ELEMENT_SECTIONS`, in the right family: `{ name: '<Name>', kind: 'CSS', code: '.<class>', partial: '<name>' }`.

## Adding a Vue component

1. Add the component in `app/javascript/vue/shared/<name>.vue`.
2. Add a demo pack in `app/javascript/packs/vue/design_system/<name>.js` that registers the component, holds the demo data and mounts with `mountWithTurbolinks(app, '#<name>-demo')`.
3. Register the pack in `config/webpack/webpack.config.js` (`entryList`) as `vue_design_system_<name>`, or it won't build.
4. Add the partial `app/views/qa_tools/design_elements/_<name>.html.erb`: a `<div id="<name>-demo">` with the component tags, followed by `<%= javascript_include_tag 'vue_design_system_<name>' %>`.
5. Add one entry to `DESIGN_ELEMENT_SECTIONS`: `{ name: '<Name>', kind: 'Vue', code: '<name>.vue', partial: '<name>' }`.

## Checking your change

- Open `/qa_tools/design_elements#de-<name>`. The page opens at your section, and the sidebar highlights it.
- Every variant and state is visible, and the keyboard reaches every control.
- Run `yarn eslint` and `bundle exec rubocop` on the files you changed.
