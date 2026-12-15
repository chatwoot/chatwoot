<script setup>
import { computed, ref } from 'vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import DraggableReorderList from './DraggableReorderList.vue';

const articles = ref([
  {
    id: 11,
    position: 10,
    title: 'Connect your first inbox',
    category: 'Getting started',
  },
  {
    id: 12,
    position: 20,
    title: 'Invite agents and assign roles',
    category: 'Getting started',
  },
  {
    id: 13,
    position: 30,
    title: 'Set up business hours and auto replies',
    category: 'Automation',
  },
  {
    id: 14,
    position: 40,
    title: 'Export conversation reports as CSV',
    category: 'Reports',
  },
]);

const sortedArticles = computed(() =>
  [...articles.value].sort((first, second) => first.position - second.position)
);

const onReorder = positions => {
  articles.value = articles.value.map(article => ({
    ...article,
    position: positions[article.id] ?? article.position,
  }));
};
</script>

<template>
  <Story
    title="Components/DraggableReorderList"
    :layout="{ type: 'grid', width: '480px' }"
  >
    <Variant title="Drag to reorder">
      <div class="p-4 bg-n-background">
        <DraggableReorderList :items="sortedArticles" @reorder="onReorder">
          <template #item="{ item, index }">
            <div
              class="flex items-center gap-3 px-4 py-3 border rounded-2xl border-n-weak bg-n-solid-1"
            >
              <Icon
                icon="i-lucide-grip-vertical"
                class="size-4 shrink-0 text-n-slate-10"
              />
              <div class="min-w-0">
                <p class="mb-0 text-sm font-medium truncate text-n-slate-12">
                  {{ item.title }}
                </p>
                <p class="mb-0 text-xs text-n-slate-11">{{ item.category }}</p>
              </div>
              <span class="text-xs ms-auto text-n-slate-10 tabular-nums">
                {{ index + 1 }}
              </span>
            </div>
          </template>
          <template #ghost="{ item }">
            <div
              class="px-4 py-3 text-sm font-medium border rounded-2xl border-n-brand bg-n-solid-1 text-n-slate-12"
            >
              {{ item.title }}
            </div>
          </template>
        </DraggableReorderList>
      </div>
    </Variant>
  </Story>
</template>
