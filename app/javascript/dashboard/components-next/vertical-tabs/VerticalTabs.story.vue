<script setup>
import { ref } from 'vue';
import VerticalTabs from './VerticalTabs.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import ToggleSwitch from 'dashboard/components-next/switch/Switch.vue';

const settingsTabs = [
  { id: 'general', label: 'General', icon: 'i-lucide-settings-2' },
  { id: 'notifications', label: 'Notifications', icon: 'i-lucide-bell' },
  { id: 'hours', label: 'Business hours', icon: 'i-lucide-clock' },
];

const plainTabs = [
  { id: 'profile', label: 'Profile' },
  { id: 'security', label: 'Password and security' },
];

const businessHours = [
  { day: 'Monday to Friday', hours: '09:00 to 18:00' },
  { day: 'Saturday', hours: '10:00 to 14:00' },
  { day: 'Sunday', hours: 'Closed' },
];

const copy = {
  generalHeading: 'General',
  generalHint: 'The name customers see when they start a conversation.',
  emailAlerts: 'Email me when a conversation is assigned to me',
  mentionAlerts: 'Email me when I am mentioned in a note',
  profileSummary: 'Odalys Brennecke, Support lead at Harbor Lane.',
  securitySummary: 'Two-factor authentication is turned on for this account.',
};

const activeSettingsTab = ref('general');
const activePlainTab = ref('profile');
const inboxName = ref('Harbor Lane Support');
const emailOnAssignment = ref(true);
const emailOnMention = ref(false);
</script>

<template>
  <Story title="Components/VerticalTabs" :layout="{ type: 'single' }">
    <Variant title="With icons">
      <div class="p-6 bg-n-background">
        <VerticalTabs
          v-model="activeSettingsTab"
          :tabs="settingsTabs"
          content-class="max-w-[32rem]"
        >
          <template #general>
            <div class="flex flex-col gap-3">
              <h6 class="text-base font-medium text-n-slate-12">
                {{ copy.generalHeading }}
              </h6>
              <Input v-model="inboxName" label="Inbox name" />
              <span class="text-sm text-n-slate-11">
                {{ copy.generalHint }}
              </span>
            </div>
          </template>
          <template #notifications>
            <div class="flex flex-col gap-4 text-sm text-n-slate-12">
              <div class="flex items-center justify-between gap-4">
                <span>{{ copy.emailAlerts }}</span>
                <ToggleSwitch v-model="emailOnAssignment" />
              </div>
              <div class="flex items-center justify-between gap-4">
                <span>{{ copy.mentionAlerts }}</span>
                <ToggleSwitch v-model="emailOnMention" />
              </div>
            </div>
          </template>
          <template #hours>
            <ul class="flex flex-col gap-2 m-0 text-sm list-none">
              <li
                v-for="slot in businessHours"
                :key="slot.day"
                class="flex items-center justify-between gap-4"
              >
                <span class="text-n-slate-12">{{ slot.day }}</span>
                <span class="text-n-slate-11">{{ slot.hours }}</span>
              </li>
            </ul>
          </template>
        </VerticalTabs>
      </div>
    </Variant>

    <Variant title="Without icons">
      <div class="p-6 bg-n-background">
        <VerticalTabs v-model="activePlainTab" :tabs="plainTabs">
          <template #profile>
            <span class="text-sm text-n-slate-12">
              {{ copy.profileSummary }}
            </span>
          </template>
          <template #security>
            <span class="text-sm text-n-slate-12">
              {{ copy.securitySummary }}
            </span>
          </template>
        </VerticalTabs>
      </div>
    </Variant>
  </Story>
</template>
