<script setup>
import { computed, ref } from 'vue';
import ComboBoxDropdown from './ComboBoxDropdown.vue';

const teams = [
  { value: 'billing', label: 'Billing and invoices', icon: 'i-lucide-coins' },
  { value: 'onboarding', label: 'Customer onboarding', icon: 'i-lucide-map' },
  { value: 'technical', label: 'Technical support', icon: 'i-lucide-wrench' },
  { value: 'sales', label: 'Sales enquiries', icon: 'i-lucide-briefcase' },
  { value: 'returns', label: 'Returns and refunds', icon: 'i-lucide-undo-2' },
];

const search = ref('');
const selectedTeam = ref('technical');
const selectedTeams = ref(['billing', 'returns']);

const matchingTeams = computed(() =>
  teams.filter(team =>
    team.label.toLowerCase().includes(search.value.toLowerCase())
  )
);

const selectTeam = team => {
  selectedTeam.value = team.value;
};

const toggleTeam = team => {
  selectedTeams.value = selectedTeams.value.includes(team.value)
    ? selectedTeams.value.filter(value => value !== team.value)
    : [...selectedTeams.value, team.value];
};
</script>

<template>
  <Story
    title="Components/ComboBoxDropdown"
    :layout="{ type: 'grid', width: '320px' }"
  >
    <Variant title="Single select with search">
      <div class="p-4 h-80 bg-n-background">
        <div class="relative">
          <ComboBoxDropdown
            v-model:search-value="search"
            open
            :options="matchingTeams"
            :selected-values="selectedTeam"
            search-placeholder="Search teams"
            empty-state="No teams match your search"
            @select="selectTeam"
          />
        </div>
      </div>
    </Variant>

    <Variant title="Multiple select">
      <div class="p-4 h-80 bg-n-background">
        <div class="relative">
          <ComboBoxDropdown
            open
            multiple
            :options="teams"
            :selected-values="selectedTeams"
            @select="toggleTeam"
          />
        </div>
      </div>
    </Variant>

    <Variant title="Loading">
      <div class="p-4 h-80 bg-n-background">
        <div class="relative">
          <ComboBoxDropdown open loading :options="[]" />
        </div>
      </div>
    </Variant>
  </Story>
</template>
