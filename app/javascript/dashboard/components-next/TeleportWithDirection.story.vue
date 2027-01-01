<script setup>
import { onMounted, ref } from 'vue';
import Button from 'dashboard/components-next/button/Button.vue';
import TeleportWithDirection from './TeleportWithDirection.vue';

const toastMessage = 'Conversation assigned to Henrik Vasquez';
const bannerMessage = 'This note was rendered inside the dashed target.';

const isToastVisible = ref(true);
const isTargetReady = ref(false);

onMounted(() => {
  isTargetReady.value = true;
});
</script>

<template>
  <Story
    title="Components/TeleportWithDirection"
    :layout="{ type: 'grid', width: '400px' }"
  >
    <Variant title="Teleported to body">
      <div class="p-4 bg-n-background">
        <Button
          :label="isToastVisible ? 'Hide toast' : 'Show toast'"
          size="sm"
          color="slate"
          @click="isToastVisible = !isToastVisible"
        />
        <TeleportWithDirection v-if="isToastVisible">
          <div
            class="fixed z-50 px-4 py-3 text-sm shadow-lg bottom-4 ltr:right-4 rtl:left-4 rounded-xl bg-n-solid-1 text-n-slate-12 outline outline-1 outline-n-container"
          >
            {{ toastMessage }}
          </div>
        </TeleportWithDirection>
      </div>
    </Variant>

    <Variant title="Teleported into a custom target">
      <div class="p-4 bg-n-background">
        <div
          id="teleport-story-target"
          class="p-3 border border-dashed rounded-xl border-n-strong"
        />
        <TeleportWithDirection v-if="isTargetReady" to="#teleport-story-target">
          <p class="mb-0 text-sm text-n-slate-12">{{ bannerMessage }}</p>
        </TeleportWithDirection>
      </div>
    </Variant>
  </Story>
</template>
