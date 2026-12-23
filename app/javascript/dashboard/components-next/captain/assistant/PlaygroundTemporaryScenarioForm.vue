<script setup>
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import Editor from 'dashboard/components-next/Editor/Editor.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import ScenarioToolSuggestions from './ScenarioToolSuggestions.vue';
import { useScenarioToolSuggestions } from './useScenarioToolSuggestions';

const props = defineProps({
  showSave: { type: Boolean, default: false },
  canSave: { type: Boolean, default: false },
  isSaving: { type: Boolean, default: false },
  toolReview: { type: Object, required: true },
});

const emit = defineEmits(['save']);

const description = defineModel('description', { type: String, default: '' });
const instruction = defineModel('instruction', { type: String, default: '' });
const included = defineModel('included', { type: Boolean, default: true });

const { t } = useI18n();

// Saving runs the same tool check as the Scenarios page, so a saved scenario gets the tools its instruction describes.
// The review lives on the session's scenario, because collapsing the scenario or switching tabs unmounts this form.
const {
  suggestions,
  isChecking,
  linkMissingTools,
  keepSuggestion,
  keepAllSuggestions,
  removeSuggestion,
} = useScenarioToolSuggestions(instruction, props.toolReview);

const onClickSave = async () => {
  if (await linkMissingTools()) return;

  emit('save');
};
</script>

<template>
  <div class="flex flex-col gap-3 border-t border-n-weak p-4">
    <TextArea
      v-model="description"
      :max-length="500"
      show-character-count
      :label="t('CAPTAIN.ASSISTANTS.SCENARIOS.ADD.NEW.FORM.DESCRIPTION.LABEL')"
    />
    <Editor
      v-model="instruction"
      :label="t('CAPTAIN.ASSISTANTS.SCENARIOS.ADD.NEW.FORM.INSTRUCTION.LABEL')"
      :show-character-count="false"
      enable-captain-tools
    />
    <ScenarioToolSuggestions
      v-if="suggestions.length"
      :suggestions="suggestions"
      @keep="keepSuggestion"
      @keep-all="keepAllSuggestions"
      @remove="removeSuggestion"
    />
    <div
      class="flex flex-wrap items-center justify-between gap-3 border-t border-n-weak pt-3"
    >
      <Button
        v-if="showSave"
        :label="t('CAPTAIN.PLAYGROUND.SETUP.SCENARIOS.ADD_PERMANENTLY')"
        variant="outline"
        color="slate"
        size="sm"
        class="!-outline-offset-1"
        :disabled="!canSave || isChecking"
        :is-loading="isSaving || isChecking"
        @click="onClickSave"
      />
      <span v-else />
      <label
        class="flex cursor-pointer items-center gap-2 text-xs font-medium text-n-slate-12"
      >
        {{ t('CAPTAIN.PLAYGROUND.SETUP.INCLUDE_IN_TEST') }}
        <Checkbox v-model="included" />
      </label>
    </div>
  </div>
</template>
