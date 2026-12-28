<script setup>
import EmojiIcon from './EmojiIcon.vue';

const emojis = ['🚀', '📚', '💳', '🛠️'];

const icons = [
  { value: 'home-line', color: '#3B82F6' },
  { value: 'star-fill', color: '#F59E0B' },
  { value: 'heart-fill', color: '#EF4444' },
  { value: 'bookmark-line', color: '#14B8A6' },
];

const categories = [
  { name: 'Getting started', value: '🚀', color: '' },
  { name: 'Billing and plans', value: 'bookmark-line', color: '#8B5CF6' },
  { name: 'Saved replies', value: 'star-fill', color: '' },
];
</script>

<template>
  <Story
    title="Components/EmojiIcon"
    :layout="{ type: 'grid', width: '360px' }"
  >
    <Variant title="Emoji values">
      <div class="flex items-center gap-4 p-4 text-2xl bg-n-background">
        <EmojiIcon v-for="emoji in emojis" :key="emoji" :value="emoji" />
      </div>
    </Variant>

    <Variant title="Icon values with color">
      <div class="flex items-center gap-4 p-4 bg-n-background">
        <EmojiIcon
          v-for="icon in icons"
          :key="icon.value"
          :value="icon.value"
          :color="icon.color"
          class="size-6"
        />
      </div>
    </Variant>

    <Variant title="Beside a label">
      <ul class="flex flex-col gap-2 p-4 m-0 list-none bg-n-background">
        <li
          v-for="category in categories"
          :key="category.name"
          class="flex items-center gap-2 text-sm text-n-slate-12"
        >
          <EmojiIcon
            :value="category.value"
            :color="category.color"
            class="flex-shrink-0 size-4"
          />
          <span>{{ category.name }}</span>
        </li>
      </ul>
    </Variant>
  </Story>
</template>
