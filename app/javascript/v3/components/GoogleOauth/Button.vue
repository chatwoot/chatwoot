<script setup>
import { ref, onMounted } from 'vue';

defineProps({
  ssoAccountId: { type: String, default: '' },
  redirectUrl: {
    type: String,
    default: '',
  },
});

const csrfToken = ref('');

onMounted(() => {
  csrfToken.value =
    document
      .querySelector('meta[name="csrf-token"]')
      ?.getAttribute('content') || '';
});
</script>

<template>
  <form class="flex flex-col" method="POST" action="/omniauth/google_oauth2">
    <input type="hidden" name="authenticity_token" :value="csrfToken" />
    <input
      v-if="redirectUrl"
      type="hidden"
      name="redirect_url"
      :value="redirectUrl"
    />
    <input
      v-if="ssoAccountId"
      type="hidden"
      name="sso_account_id"
      :value="ssoAccountId"
    />
    <button
      type="submit"
      class="inline-flex justify-center w-full px-4 py-3 bg-n-background dark:bg-n-solid-3 items-center rounded-md shadow-sm ring-1 ring-inset ring-n-container dark:ring-n-container focus:outline-offset-0 hover:bg-n-alpha-2 dark:hover:bg-n-alpha-2"
    >
      <span class="i-logos-google-icon h-6" />
      <span class="ml-2 text-base font-medium text-n-slate-12">
        {{ $t('LOGIN.OAUTH.GOOGLE_LOGIN') }}
      </span>
    </button>
  </form>
</template>
