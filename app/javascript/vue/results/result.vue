<template>
  <div ref="resultContainer"
       class="result-wrapper p-4 mb-4 rounded pr-8 relative"
       @drop.prevent="dropFile"
       @dragenter.prevent="dragEnter($event)"
       @dragover.prevent
       :data-id="result.id"
       :class="{
        'bg-sn-super-light-blue': dragingFile,
        'bg-white': !dragingFile,
        'locked': locked,
        'pointer-events-none': addingContent
      }"
       :data-e2e="`e2e-CO-task-result${result.id}`"
  >
    <div class="text-xl items-center flex flex-col text-sn-blue h-full justify-center left-0 absolute top-0 w-full"
         v-if="dragingFile"
         @dragleave.prevent="dragingFile = false">
      {{ i18n.t('my_modules.results.drop_message', { name: result.attributes.name }) }}
      <StorageUsage v-if="showStorageUsage()" :parent="result"/>
    </div>
    <div :class="{ 'opacity-0 pointer-events-none': dragingFile }">
      <div class="result-header flex justify-between">
        <div class="result-head-left flex items-start flex-grow gap-4">
          <a ref="toggleElement" class="result-collapse-link hover:no-underline focus:no-underline py-0.5 border-0 border-y border-transparent border-solid text-sn-black"
              :href="'#resultBody' + result.id"
              data-toggle="collapse"
              data-remote="true"
              :data-e2e="`e2e-BT-task-result${result.id}-visibilityToggle`"
              @click="toggleCollapsed">
            <span class="sn-icon sn-icon-right "></span>
          </a>
          <InlineEdit
            :value="result.attributes.name"
            class="flex-grow font-bold text-base"
            :class="{ 'pointer-events-none': !urls.update_url }"
            :singleLine="false"
            :characterLimit="255"
            :allowBlank="false"
            :attributeName="`${i18n.t('Result')} ${i18n.t('name')}`"
            :autofocus="editingName"
            :placeholder="i18n.t('my_modules.results.placeholder')"
            :defaultValue="i18n.t('my_modules.results.default_name')"
            :timestamp="i18n.t(`protocols.steps.timestamp`, {
              date: result.attributes.created_at,
              user: result.attributes.created_by
            })"
            :data-e2e="`task-result${result.id}`"
            @editingEnabled="editingName = true"
            @editingDisabled="editingName = false"
            :editOnload="result.newResult == true"
            @update="updateName"
          />
        </div>
        <div class="result-head-right flex elements-actions-container">
          <input type="file" class="hidden" ref="fileSelector" @change="loadFromComputer" multiple />
          <MenuDropdown
            :listItems="this.insertMenu"
            :btnText="i18n.t('my_modules.results.insert.button')"
            :position="'right'"
            :caret="true"
            :data-e2e="`e2e-DD-task-result${result.id}-insertContent`"
            :disableOverflow="true"
            @create:custom_well_plate="openCustomWellPlateModal"
            @create:table="(...args) => this.createElement('table', ...args)"
            @create:checklist="createElement('checklist')"
            @create:text="createElement('text')"
            @create:form="openFormSelectModal = true"
            @create:file="openLoadFromComputer"
            @create:wopi_file="openWopiFileModal"
            @create:ove_file="openOVEditor"
            @create:marvinjs_file="openMarvinJsModal($refs.marvinJsButton)"
          ></MenuDropdown>
          <span
            class="new-marvinjs-upload-button hidden"
            :data-object-id="result.id"
            ref="marvinJsButton"
            :data-marvin-url="result.attributes.marvinjs_context?.marvin_js_asset_url"
            :data-object-type="result.attributes.type"
            tabindex="0"
          ></span> <!-- Hidden element to support legacy code -->
          <template v-if="result.attributes.steps.length == 0">
            <button
              v-if="urls.update_url"
              ref="linkButton"
              :title="i18n.t('my_modules.results.link_steps')"
              class="btn btn-light icon-btn"
              @click="this.openLinkStepsModal = true"
              :data-e2e="`e2e-BT-task-result${result.id}-linkStep`"
            >
              {{ i18n.t('my_modules.results.link_to_step') }}
            </button>
          </template>
          <GeneralDropdown v-else ref="linkedStepsDropdown"  position="right">
            <template v-slot:field>
              <button
                ref="linkButton"
                class="btn btn-light icon-btn"
                :title="i18n.t('my_modules.results.linked_steps')"
                :data-e2e="`e2e-DD-task-result${result.id}-linkStep-showLinked`"
              >
                <i class="sn-icon sn-icon-steps"></i>
                <span class="absolute top-1 -right-1 h-4 min-w-4 bg-sn-science-blue text-white flex items-center justify-center rounded-full text-[10px]">
                  {{ result.attributes.steps.length }}
                </span>
              </button>
            </template>
            <template v-slot:flyout>
              <div class="overflow-y-auto max-h-[calc(50vh_-_6rem)]">
                <a v-for="step in result.attributes.steps"
                  :key="step.id"
                  :title="step.name"
                  :href="protocolUrl(step.id, step.archived)"
                  class="py-2.5 px-3 hover:bg-sn-super-light-grey cursor-pointer block hover:no-underline text-sn-blue truncate"
                  :data-e2e="`e2e-BT-task-result${result.id}-linkStep-step${step.id}`"
                >
                  <i v-if="step.archived" class="sn-icon sn-icon-archived"></i>
                  {{ step.name }}
                </a>
              </div>
              <template v-if="urls.update_url">
                <hr class="my-0">
                <div
                  class="py-2.5 px-3 hover:bg-sn-super-light-grey cursor-pointer text-sn-blue"
                  @click="this.openLinkStepsModal = true; $refs.linkedStepsDropdown.closeMenu()"
                  :data-e2e="`e2e-BT-task-result${result.id}-linkStep-manage`"
                >
                  {{ i18n.t('protocols.steps.manage_links') }}
                </div>
              </template>
            </template>
          </GeneralDropdown>
          <a href="#"
            v-if="result.attributes.type == 'Result'"
            ref="comments"
            class="open-comments-sidebar btn icon-btn btn-light"
            data-turbolinks="false"
            data-object-type="Result"
            :data-object-id="result.id"
            :data-e2e="`e2e-BT-task-result${result.id}-comments`"
          >
            <i class="sn-icon sn-icon-comments"></i>
            <span class="comments-counter" :class="{ 'hidden': !result.attributes.comments_count }"
                  :id="`comment-count-${result.id}`">
                {{ result.attributes.comments_count }}
            </span>
          </a>
          <button v-if="urls.pin_url" class="btn btn-light icon-btn" :title="i18n.t('my_modules.results.actions.pin')" @click="pinResult" :data-e2e="`e2e-BT-task-result${result.id}-pin`">
            <i class="sn-icon sn-icon-pin"></i>
          </button>
          <button v-if="urls.unpin_url" class="btn btn-light icon-btn" :title="i18n.t('my_modules.results.actions.unpin')" @click="unpinResult" :data-e2e="`e2e-BT-task-result${result.id}-unpin`">
            <i class="sn-icon sn-icon-pinned"></i>
          </button>
          <a v-if="!locked &&  this.result.attributes.lock_enabled"
            class="btn btn-light icon-btn e2e-BT-protocol-result-resultOptions-manage"
            data-toggle="modal"
            :data-e2e="`e2e-BT-protocol-result${this.result.id}-resultOptions-manage`"
            :data-sn-tooltip="i18n.t('my_modules.results.actions.edit_content')"
            @click="openReorderModal()"
            @keyup.enter="openReorderModal()"
            tabindex="0">
            <i class="sn-icon sn-icon-steps-manage" aria-hidden="true"></i>
          </a>
          <a v-else-if="!locked && this.result.attributes.urls.reorder_elements_url && this.elements.length > 1"
            class="btn btn-light icon-btn e2e-BT-protocol-result-resultOptions-reorder"
            data-toggle="modal"
            :data-e2e="`e2e-BT-protocol-result${this.result.id}-resultOptions-reorder`"
            :data-sn-tooltip="i18n.t('my_modules.results.actions.rearrange_content')"
            @click="openReorderModal()"
            @keyup.enter="openReorderModal"
            tabindex="0" >
            <i class="sn-icon sn-icon-sort" aria-hidden="true"></i>
          </a>
          <MenuDropdown
            v-if="!locked"
            :listItems="this.actionsMenu"
            :btnClasses="'btn btn-light icon-btn'"
            :position="'right'"
            :btnIcon="'sn-icon sn-icon-more-hori'"
            :data-e2e="`e2e-DD-task-result${result.id}-optionsMenu`"
            @duplicate="duplicateResult"
            @archive="showArchiveModal"
            @delete="showDeleteModal"
            @pin="pinResult"
            @unpin="unpinResult"
          ></MenuDropdown>
        </div>
      </div>
      <deleteResultModal v-if="confirmingDelete" @confirm="deleteResult" @cancel="closeDeleteModal"/>

      <template v-if="result.attributes.lock_enabled">
        <ManageItemsModal
          v-if="reordering"
          :items="reorderableElements"
          :subject="result"
          @reorder="updateElementOrder"
          @toggle-lock="toggleItemLock"
          @toggle-lock-attachments="toggleAttachmentsLock"
          @close="closeReorderModal"
          dataE2e="protocol-result-manage"
        ></ManageItemsModal>
      </template>
      <template v-else>
        <ReorderableItemsModal v-if="reordering"
          :title="i18n.t('my_modules.modals.reorder_results.title')"
          :items="reorderableElements"
          dataE2e="protocol-result-reorder"
          @reorder="updateElementOrder"
          @close="closeReorderModal"
        />
      </template>
      <div class="collapse in pl-10" :id="'resultBody' + result.id">
        <div v-for="(element, index) in orderedElements" :key="`${element.id}-${element.type}`">
          <component
            :is="elements[index].type"
            class="result-element"
            ref="resultComponent"
            :element.sync="elements[index]"
            :inRepository="inRepository"
            :reorderElementUrl="elements.length > 1 ? urls.reorder_elements_url : ''"
            :assignableMyModuleId="result.attributes.my_module_id"
            :isNew="element.isNew"
            :dataE2e="`task-result${result.id}`"
            e2eClass="task-result"
            :editingFlags="editingFlagsFor(element.id)"
            :remoteVersion="remoteVersionFor(element.id)"
            @component:adding-content="($event) => addingContent = $event"
            @component:delete="removeElement"
            @component:archive="removeElement"
            @component:restore="removeElement"
            @component:editing-start="createEditingFlag"
            @component:editing-end="destroyEditingFlag"
            @update="updateElement"
            @reorder="openReorderModal"
            @component:insert="insertElement"
            @moved="moveElement"
          />
        </div>
        <Attachments v-if="attachments.length"
                      :parent="result"
                      :attachments="attachments"
                      :attachmentsReady="attachmentsReady"
                      :dataE2e="`task-result${result.id}`"
                      e2eClass="task-result"
                      @attachments:openFileModal="showFileModal = true"
                      @attachment:deleted="attachmentDeleted"
                      @attachment:update="updateAttachment"
                      @attachment:uploaded="loadAttachments"
                      @attachment:moved="moveAttachment"
                      @attachments:order="changeAttachmentsOrder"
                      @attachments:viewMode="changeAttachmentsViewMode"
                      @attachment:viewMode="updateAttachmentViewMode"/>
        <ContentToolbar
          v-if="orderedElements.length > 2 && insertMenu.length > 0"
          :insertMenu="insertMenu"
          @create:custom_well_plate="openCustomWellPlateModal"
          @create:table="(...args) => this.createElement('table', ...args)"
          @create:text="createElement('text')"
          @create:form="openFormSelectModal = true"
          @create:file="openLoadFromComputer"
          @create:wopi_file="openWopiFileModal"
          @create:ove_file="openOVEditor"
          @create:marvinjs_file="openMarvinJsModal($refs.marvinJsButton)"
        ></ContentToolbar>

        <CustomWellPlateModal v-if="customWellPlate"
          @cancel="closeCustomWellPlateModal"
          @create:table="(...args) => this.createElement('table', ...args)"
        />
        <Teleport to="body">
          <LinkStepsModal
            v-if="openLinkStepsModal"
            :result="result"
            :protocolId="protocolId"
            @updateResult="updateLinkedSteps"
            @close="openLinkStepsModal = false"
          />
          <archiveResultModal v-if="confirmingArchive" @confirm="archiveResult" @close="closeArchiveModal"/>
          <SelectFormModal
            v-if="openFormSelectModal"
            @close="openFormSelectModal = false"
            @submit="createElement('form_response', null, null, $event); openFormSelectModal = false"
          />
        </Teleport>
      </div>
    </div>
  </div>
</template>

<script>
import axios from '../../packs/custom_axios.js';
import ReorderableItemsModal from '../shared/reorderable_items_modal.vue';
import Table from '../shared/content/table.vue';
import ResultText from '../shared/content/text.vue';
import FormResponse from '../shared/content/form_response.vue';
import Attachments from '../shared/content/attachments.vue';
import InlineEdit from '../shared/inline_edit.vue';
import MenuDropdown from '../shared/menu_dropdown.vue';
import GeneralDropdown from '../shared/general_dropdown.vue';
import LinkStepsModal from './modals/link_steps.vue'
import ContentToolbar from '../shared/content/content_toolbar';
import ManageItemsModal from '../shared/manage_items_modal.vue'
import CustomWellPlateModal from '../shared/content/modal/custom_well_plate_modal.vue'
import SelectFormModal from '../shared/content/modal/form_select.vue';
import archiveResultModal from './modals/archive_result.vue';
import deleteResultModal from './delete_result.vue';
import EditingTag from '../shared/snippets/editing_tag.vue';

import AttachmentsMixin from '../shared/content/mixins/attachments.js';
import WopiFileModal from '../shared/content/attachments/mixins/wopi_file_modal.js';
import OveMixin from '../shared/content/attachments/mixins/ove.js';
import UtilsMixin from '../mixins/utils.js';
import ResultCommonMixin from './mixins/result_common.js';
import DeleteMixin from '../shared/content/mixins/delete.js';
import EditingFlagMixin from '../shared/content/mixins/editing_flag.js';
import StorageUsage from '../shared/content/attachments/storage_usage.vue';

export default {
  name: 'Results',
  props: {
    result: { type: Object, required: true },
    resultToReload: { type: Number, required: false },
    protocolId: { type: Number, required: false },
    activeDragResult: {
      required: false
    },
  },
  data() {
    return {
      reordering: false,
      addingContent: false,
      showFileModal: false,
      dragingFile: false,
      confirmingArchive: false,
      customWellPlate: false,
      openFormSelectModal: false,
      openLinkStepsModal: false,
      wellPlateOptions: [
        {
          text: I18n.t('protocols.steps.insert.well_plate_options.custom'),
          emit: 'create:custom_well_plate',
          data_e2e: `e2e-DO-task-result${this.result.id}-insertMenu-wellPlate-custom`
        },
        {
          text: I18n.t('protocols.steps.insert.well_plate_options.32_x_48'), emit: 'create:table',
          params: [32, 48],
          data_e2e: `e2e-DO-task-result${this.result.id}-insertMenu-wellPlate-32`
        },
        {
          text: I18n.t('protocols.steps.insert.well_plate_options.16_x_24'), emit: 'create:table',
          params: [16, 24],
          data_e2e: `e2e-DO-task-result${this.result.id}-insertMenu-wellPlate-16`
        },
        {
          text: I18n.t('protocols.steps.insert.well_plate_options.8_x_12'), emit: 'create:table',
          params: [8, 12],
          data_e2e: `e2e-DO-task-result${this.result.id}-insertMenu-wellPlate-8`
        },
        {
          text: I18n.t('protocols.steps.insert.well_plate_options.6_x_8'), emit: 'create:table',
          params: [6, 8],
          data_e2e: `e2e-DO-task-result${this.result.id}-insertMenu-wellPlate-6`
        },
        {
          text: I18n.t('protocols.steps.insert.well_plate_options.4_x_6'), emit: 'create:table',
          params: [4, 6],
          data_e2e: `e2e-DO-task-result${this.result.id}-insertMenu-wellPlate-4`
        },
        {
          text: I18n.t('protocols.steps.insert.well_plate_options.3_x_4'), emit: 'create:table',
          params: [3, 4],
          data_e2e: `e2e-DO-task-result${this.result.id}-insertMenu-wellPlate-3`
        },
        {
          text: I18n.t('protocols.steps.insert.well_plate_options.2_x_3'), emit: 'create:table',
          params: [2, 3],
          data_e2e: `e2e-DO-task-result${this.result.id}-insertMenu-wellPlate-2`
        }
      ],
      editingName: false
    };
  },
  mixins: [UtilsMixin, AttachmentsMixin, WopiFileModal, OveMixin, ResultCommonMixin, DeleteMixin, EditingFlagMixin],
  components: {
    ReorderableItemsModal,
    Table,
    ResultText,
    FormResponse,
    Attachments,
    InlineEdit,
    MenuDropdown,
    StorageUsage,
    ContentToolbar,
    CustomWellPlateModal,
    SelectFormModal,
    LinkStepsModal,
    GeneralDropdown,
    archiveResultModal,
    deleteResultModal,
    ManageItemsModal,
    EditingTag
  },
  watch: {
    activeDragResult() {
      if (this.activeDragResult !== this.result.id && this.dragingFile) {
        this.dragingFile = false;
      }
    }
  },
  computed: {
    reorderableElements() {
      return this.orderedElements.map((e) => ({ id: e.id, attributes: e }));
    },
    cantUploadFiles() {
      return (this.result.type == 'results' && this.result.attributes.attachments_locked);
    },
    inRepository() {
      return this.result.type === 'result_templates';
    },
    filesMenu() {
      let menu = [];
      if (this.urls.upload_attachment_url) {
        menu = menu.concat([{
          text: this.i18n.t('my_modules.results.insert.add_file'),
          emit: 'create:file',
          data_e2e: `e2e-DO-task-result${this.result.id}-insertMenu-file-addFromPc`
        }]);
      }
      if (this.result.attributes.wopi_enabled) {
        menu = menu.concat([{
          text: this.i18n.t('assets.create_wopi_file.button_text'),
          emit: 'create:wopi_file',
          data_e2e: `e2e-DO-task-result${this.result.id}-insertMenu-file-wopi`
        }]);
      }
      if (this.result.attributes.open_vector_editor_context.new_sequence_asset_url) {
        menu = menu.concat([{
          text: this.i18n.t('open_vector_editor.new_sequence_file'),
          emit: 'create:ove_file',
          data_e2e: `e2e-DO-task-result${this.result.id}-insertMenu-file-sequence`
        }]);
      }
      if (this.result.attributes.marvinjs_enabled) {
        menu = menu.concat([{
          text: this.i18n.t('marvinjs.new_button'),
          emit: 'create:marvinjs_file',
          data_e2e: `e2e-DO-task-result${this.result.id}-insertMenu-file-chemical`
        }]);
      }
      return menu;
    },
    insertMenu() {
      let menu = [];
      if (this.urls.update_url) {
        menu = menu.concat([{
          text: this.i18n.t('my_modules.results.insert.text'),
          icon: 'sn-icon sn-icon-result-text',
          emit: 'create:text',
          data_e2e: `e2e-DO-task-result${this.result.id}-insertMenu-text`
        }, {
          text: this.i18n.t('my_modules.results.insert.attachment'),
          submenu: this.filesMenu,
          icon: 'sn-icon sn-icon-file',
          disabled: this.cantUploadFiles,
          position: 'left',
          data_e2e: `e2e-DO-task-result${this.result.id}-insertMenu-file`
        }, {
          text: this.i18n.t('my_modules.results.insert.table'),
          icon: 'sn-icon sn-icon-tables',
          emit: 'create:table',
          data_e2e: `e2e-DO-task-result${this.result.id}-insertMenu-table`
        }, {
          text: this.i18n.t('my_modules.results.insert.well_plate'),
          icon: 'sn-icon sn-icon-tables',
          submenu: this.wellPlateOptions,
          position: 'left',
          data_e2e: `e2e-DO-task-result${this.result.id}-insertMenu-wellPlate`
        }]);
      }

      if (this.urls.create_form_response_url) {
        menu = menu.concat([{
          text: this.i18n.t('protocols.steps.insert.form'),
          icon: 'sn-icon sn-icon-forms',
          emit: 'create:form',
          data_e2e: `e2e-DO-task-result${this.result.id}-insertMenu-form`
        }]);
      }

      return menu;
    },
    actionsMenu() {
      let menu = [];
      if (this.urls.duplicate_url && !this.result.attributes.archived) {
        menu = menu.concat([{
          text: this.i18n.t('my_modules.results.actions.duplicate'),
          emit: 'duplicate',
          data_e2e: `e2e-DO-task-result${this.result.id}-optionsMenu-duplicate`,
          e2e_class: 'e2e-BT-task-result-optionsMenu-duplicate'
        }]);
      }
      if (this.urls.archive_url) {
        menu = menu.concat([{
          text: this.i18n.t('my_modules.results.actions.archive'),
          emit: 'archive',
          data_e2e: `e2e-DO-task-result${this.result.id}-optionsMenu-archive`,
          e2e_class: 'e2e-DO-task-result-optionsMenu-archive'
        }]);
      }
      if (this.urls.delete_url) {
        menu = menu.concat([{
          text: this.i18n.t('my_modules.results.actions.delete'),
          emit: 'delete',
          data_e2e: `e2e-DO-task-result${this.result.id}-optionsMenu-delete`,
          e2e_class: 'e2e-DO-task-result-optionsMenu-delete'
        }]);
      }
      return menu;
    }
  },
  methods: {
    dragEnter(e) {
      if (!this.urls.upload_attachment_url ||
          this.cantUploadFiles) return;

      // Detect if dragged element is a file
      // https://stackoverflow.com/a/8494918
      const dt = e.dataTransfer;
      if (dt.types && (dt.types.indexOf ? dt.types.indexOf('Files') !== -1 : dt.types.contains('Files'))) {
        this.dragingFile = true;
        this.$emit('result:drag_enter', this.result.id);
      }
    },
    showStorageUsage() {
      return (this.elements.length || this.attachments.length) && !this.isCollapsed && this.result.attributes.storage_limit;
    },
    openReorderModal() {
      this.reordering = true;
    },
    closeReorderModal() {
      this.reordering = false;
    },
    updateElementOrder(orderedElements) {
      orderedElements.forEach((element, position) => {
        const index = this.elements.findIndex((e) => e.id === element.id && e.type === element.attributes.type);
        this.elements[index].position = position;
      });

      const elementPositions = {
        result_orderable_element_positions: this.elements.map(
          (element) => [element.orderable_element_id, element.position]
        )
      };

      axios.post(this.urls.reorder_elements_url, elementPositions, {
        headers: {
          'Content-Type': 'application/json',
          Accept: 'application/json'
        }
      })
        .then(() => {
          this.$emit('resultUpdated');
        })
        .catch(() => {
          HelperModule.flashAlertMsg(this.i18n.t('errors.general'), 'danger');
        });
    },
    updateElement(element, skipRequest = false, callback) {
      let index = this.elements.findIndex((e) => e.id === element.id && e.type === element.type);

      if (!this.elements[index]) return;

      element.isNew = false;

      if (skipRequest || !element.urls?.update_url) {
        this.elements.splice(index, 1, element);
        this.$emit('resultUpdated');
      } else {
        axios.put(
          element.urls.update_url,
          element
        ).then((result) => {
            this.elements.splice(index, 1, result.data);
            this.$emit('resultUpdated');

            // optional callback after successful update
            if(typeof callback === 'function') {
              callback();
            }
        }).catch(() => {
          HelperModule.flashAlertMsg(this.i18n.t('errors.general_saving_data'), 'danger');
        })
      }
    },
    insertElement(element) {
      const { position } = element;
      this.elements = this.elements.map((s) => {
        if (s.position >= position) {
          s.position += 1;
        }
        return s;
      });
      this.elements.push(element);
    },
    updateAttachment(attachment) {
      const index = this.attachments.findIndex((a) => a.id === attachment.id);
      if (index !== -1) {
        this.attachments[index] = attachment;
      }
    },
    createElement(elementType, tableDimensions = null, name = '', formId = null) {
      let plateTemplate = tableDimensions != null;
      tableDimensions ||= [5, 8];

      axios.post(this.urls[`create_${elementType}_url`], { tableDimensions, plateTemplate, name, form_id: formId }).then((response) => {
        const result = response.data;
        result.isNew = true;
        this.elements.push(result);

        if (this.isCollapsed) {
          this.$refs.toggleElement.click();
        }
        this.$emit('resultUpdated');

        this.$parent.$nextTick(() => {
          const children = this.$refs.resultContainer.querySelectorAll('.result-element');
          const lastChild = children[children.length - 1];

          lastChild.scrollIntoView(false);
          window.scrollBy({
            top: 200,
            behavior: 'smooth'
          });
        });
      }).catch(() => {
        HelperModule.flashAlertMsg(this.i18n.t('errors.general'), 'danger');
      });
    },
    openCustomWellPlateModal() {
      this.customWellPlate = true;
    },
    closeCustomWellPlateModal() {
      this.customWellPlate = false;
    },
    showArchiveModal() {
      if (this.elements.some(e => e.type === 'Table')) {
        this.confirmingArchive = true;
      } else {
        this.archiveResult();
      }
    },
    closeArchiveModal() {
      this.confirmingArchive = false;
    },
    archiveResult() {
      axios.post(this.urls.archive_url).then((response) => {
        this.$emit('result:archived', this.result.id);
      }).catch(() => {
        HelperModule.flashAlertMsg(this.i18n.t('errors.general'), 'danger');
      });
    },
    duplicateResult() {
      axios.post(this.urls.duplicate_url).then((_) => {
        this.$emit('result:duplicated');
      }).catch(() => {
        HelperModule.flashAlertMsg(this.i18n.t('errors.general'), 'danger');
      });
    },
    pinResult() {
      axios.post(this.urls.pin_url).then((_) => {
        this.$emit('result:pin_changed');
      }).catch(() => {
        HelperModule.flashAlertMsg(this.i18n.t('errors.general'), 'danger');
      });
    },
    unpinResult() {
      axios.post(this.urls.unpin_url).then((_) => {
        this.$emit('result:pin_changed');
      }).catch(() => {
        HelperModule.flashAlertMsg(this.i18n.t('errors.general'), 'danger');
      });
    },
    moveElement(position, target_id) {
      this.elements.splice(position, 1);
      this.elements.map((e) => {
        if (e.position >= position) {
          e.position -= 1;
        }
        return e;
      });
      this.$emit('resultUpdated');
      this.$emit('result:move_element', target_id);
    },
    moveAttachment(id, target_id) {
      this.attachments = this.attachments.filter((a) => a.id !== id);
      this.$emit('resultUpdated');
      this.$emit('result:move_attachment', target_id);
    },
    updateName(name) {
      axios.patch(this.urls.update_url, { result: { name } }).then((_) => {
        this.$emit('updated');
      }).catch(() => {
        HelperModule.flashAlertMsg(this.i18n.t('errors.general'), 'danger');
      });
    },
    toggleAttachmentsLock() {
      axios.patch(this.urls.update_url, {
        result: {attachments_locked: !this.result.attributes.attachments_locked}
      }).then((response) => {
        const result = response.data.data;
        this.$emit('result:update', result.id, {attachments_locked: result.attributes.attachments_locked});
        this.loadAttachments();
      }).catch(() => {
        HelperModule.flashAlertMsg(this.i18n.t('errors.general'), 'danger');
      });
    },
    toggleItemLock(item) {
      const url = item.attributes.locked ? item.attributes.urls.unlock_url : item.attributes.urls.lock_url;
      axios.post(url).then(() => {
        item.attributes.locked = !item.attributes.locked;
      }).catch(() => {
        HelperModule.flashAlertMsg(this.i18n.t('errors.general'), 'danger');
      });
    },
    updateLinkedSteps(steps) {
      window.destroyTooltip(this.$refs.linkButton);

      this.$emit('result:update', this.result.id,{
        steps: steps
      });

      this.$nextTick(() => window.initTooltip(this.$refs.linkButton));
    }
  }
};
</script>
