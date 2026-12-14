<script setup>
import { onMounted, ref } from 'vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import SidePanel from './SidePanel.vue';

const panelRef = ref(null);
const policyName = ref('Weekday first response');
const policyDescription = ref(
  'Applies to conversations created between Monday and Friday in the support inbox.'
);

onMounted(() => panelRef.value.open());
</script>

<template>
  <Story title="Components/SidePanel" :layout="{ type: 'single' }">
    <Variant title="Form with footer actions">
      <div class="p-4 h-96 bg-n-background">
        <Button label="Open side panel" size="sm" @click="panelRef.open()" />
        <SidePanel
          ref="panelRef"
          title="Edit SLA policy"
          description="Changes apply to conversations created after you save."
          width="lg"
        >
          <template #header-actions>
            <Button ghost slate sm icon="i-lucide-history" />
          </template>
          <div class="space-y-4">
            <Input v-model="policyName" label="Policy name" />
            <TextArea v-model="policyDescription" label="Description" />
          </div>
          <template #footer>
            <div class="flex justify-end gap-2">
              <Button
                label="Cancel"
                color="slate"
                variant="faded"
                @click="panelRef.close()"
              />
              <Button label="Save policy" @click="panelRef.close()" />
            </div>
          </template>
        </SidePanel>
      </div>
    </Variant>
  </Story>
</template>
