<script setup>
import { ref } from 'vue';
import Banner from './Banner.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';

const notices = [
  {
    color: 'slate',
    text: 'This inbox is archived and no longer receives messages.',
  },
  {
    color: 'blue',
    text: 'A new version of the message templates is available.',
  },
  { color: 'teal', text: 'Your custom domain is verified and live.' },
  {
    color: 'amber',
    text: 'Your trial ends in 5 days. Add a payment method to continue.',
  },
  { color: 'ruby', text: 'We could not deliver 14 messages from this inbox.' },
];

const expiredText =
  'Your Instagram connection has expired. Reconnect to keep receiving messages.';
const reconnectingText = 'Reconnecting your Instagram account.';
const restrictedText =
  'This WhatsApp number is restricted. New conversations are paused until the review is complete.';

const reconnectCount = ref(0);
</script>

<template>
  <Story title="Components/Banner" :layout="{ type: 'grid', width: '640px' }">
    <Variant title="Colors">
      <div class="flex flex-col gap-3 p-4 bg-n-background">
        <Banner
          v-for="notice in notices"
          :key="notice.color"
          :color="notice.color"
        >
          {{ notice.text }}
        </Banner>
      </div>
    </Variant>

    <Variant title="With action">
      <div class="flex flex-col gap-3 p-4 bg-n-background">
        <Banner
          color="ruby"
          :action-label="`Click to reconnect (${reconnectCount})`"
          @action="reconnectCount += 1"
        >
          {{ expiredText }}
        </Banner>
        <Banner color="ruby" action-label="Click to reconnect" is-loading>
          {{ reconnectingText }}
        </Banner>
      </div>
    </Variant>

    <Variant title="Icon and custom actions">
      <div class="p-4 bg-n-background">
        <Banner color="amber">
          <div class="flex items-start gap-3 text-start">
            <Icon
              icon="i-lucide-triangle-alert"
              class="flex-shrink-0 size-4 mt-0.5"
            />
            <span>{{ restrictedText }}</span>
          </div>
          <template #actions>
            <div class="flex items-center gap-2">
              <Button label="Dismiss" size="sm" variant="ghost" color="amber" />
              <Button label="View details" size="sm" color="amber" />
            </div>
          </template>
        </Banner>
      </div>
    </Variant>
  </Story>
</template>
