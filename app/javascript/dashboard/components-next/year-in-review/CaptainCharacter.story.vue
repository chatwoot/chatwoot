<script setup>
import CaptainCharacter from './CaptainCharacter.vue';
import { CAPTAIN_POSES, CAPTAIN_PROPS } from './slides';

const heldProps = Object.values(CAPTAIN_PROPS);
</script>

<template>
  <Story
    title="Components/YearInReview/CaptainCharacter"
    :layout="{ type: 'grid', width: '400px' }"
  >
    <Variant title="Wave">
      <div class="p-4 bg-n-violet-3">
        <CaptainCharacter :pose="CAPTAIN_POSES.WAVE" class="w-48" />
      </div>
    </Variant>

    <Variant title="Celebrate">
      <div class="p-4 bg-n-violet-3">
        <CaptainCharacter :pose="CAPTAIN_POSES.CELEBRATE" class="w-48" />
      </div>
    </Variant>

    <Variant title="Hold each prop">
      <div class="grid grid-cols-2 gap-4 p-4 bg-n-blue-3">
        <CaptainCharacter
          v-for="prop in heldProps"
          :key="prop"
          :pose="CAPTAIN_POSES.HOLD"
          :prop="prop"
          class="w-40"
        />
      </div>
    </Variant>
  </Story>
</template>
