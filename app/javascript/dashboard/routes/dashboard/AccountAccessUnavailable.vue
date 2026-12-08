<script setup>
import EmptyState from 'dashboard/components/widgets/EmptyState.vue';
</script>

<template>
  <div class="flex h-full w-full items-center justify-center bg-n-slate-2">
    <EmptyState
      class="max-w-lg"
      :title="$t('APP_GLOBAL.ACCOUNT_ACCESS_UNAVAILABLE.TITLE')"
      :message="$t('APP_GLOBAL.ACCOUNT_ACCESS_UNAVAILABLE.MESSAGE')"
    />
  </div>
</template>
