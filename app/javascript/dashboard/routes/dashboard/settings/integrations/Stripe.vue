<script setup>
import { computed, ref, onMounted } from 'vue';
import { useEventListener } from '@vueuse/core';
import { useRoute } from 'vue-router';
import { useStore, useFunctionGetter } from 'dashboard/composables/store';
import { formatNumericDate } from 'dashboard/helper/calendarMonths';
import { useBranding } from 'shared/composables/useBranding';
import { useAccount } from 'dashboard/composables/useAccount';
import { useCaptain } from 'dashboard/composables/useCaptain';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import StripeAPI from 'dashboard/api/integrations/stripe';
import IntegrationsAPI from 'dashboard/api/integrations';
import Button from 'dashboard/components-next/button/Button.vue';
import Label from 'dashboard/components-next/label/Label.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import SettingsToggleSection from 'dashboard/components-next/Settings/SettingsToggleSection.vue';
import SettingsLayout from '../SettingsLayout.vue';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import StripeCaptainSettings from './StripeCaptainSettings.vue';

const store = useStore();
const { replaceInstallationName } = useBranding();
const { captainEnabled } = useCaptain();
const { isCloudFeatureEnabled } = useAccount();
const captainStripeEnabled = computed(
  () =>
    captainEnabled.value && isCloudFeatureEnabled(FEATURE_FLAGS.CAPTAIN_STRIPE)
);
const route = useRoute();
const integration = useFunctionGetter('integrations/getIntegration', 'stripe');
const loading = ref(true);
const loaded = ref(false);
const available = ref(false);
const busy = ref(false);
const error = ref(!!route.query.error);
const account = ref(null);
const disconnectDialogRef = ref(null);
let refreshVersion = 0;
const STRIPE_LOGO = '/dashboard/images/integrations/stripe.svg';
const STRIPE_LOGO_DARK = '/dashboard/images/integrations/stripe-dark.svg';

const dashboardURL = computed(() => {
  const { account_id: accountId, mode } = account.value;
  return `https://dashboard.stripe.com/${accountId}/${mode === 'live' ? '' : 'test/'}dashboard`;
});

const loadIntegration = async () => {
  refreshVersion += 1;
  const version = refreshVersion;
  try {
    const { data } = await IntegrationsAPI.get();
    if (version !== refreshVersion) return;

    const stripe = data.payload.find(item => item.id === 'stripe');
    const details =
      stripe && (stripe.enabled || stripe.cleanup_only)
        ? (await StripeAPI.get()).data
        : null;
    if (version !== refreshVersion) return;

    store.commit('integrations/SET_INTEGRATIONS', data.payload);
    available.value = !!stripe && !stripe.cleanup_only;
    account.value = details;
    loaded.value = true;
  } catch (err) {
    if (version === refreshVersion) throw err;
  }
};

const connect = async () => {
  refreshVersion += 1;
  busy.value = true;
  error.value = false;
  try {
    const { data } = await StripeAPI.connect();
    window.location.assign(data.url);
  } catch {
    error.value = true;
  } finally {
    busy.value = false;
  }
};

const disconnect = async () => {
  refreshVersion += 1;
  busy.value = true;
  error.value = false;
  try {
    await StripeAPI.disconnect();
    account.value = null;
    store.commit('integrations/DELETE_INTEGRATION', {
      id: 'stripe',
      enabled: false,
      hooks: [],
    });
    await loadIntegration();
  } catch {
    error.value = true;
  } finally {
    busy.value = false;
  }
};

const confirmDisconnect = async () => {
  await disconnect();
  disconnectDialogRef.value?.close();
};

useEventListener(window, 'focus', async () => {
  if (!loaded.value || busy.value) return;

  try {
    await loadIntegration();
  } catch {
    error.value = true;
  }
});

onMounted(async () => {
  try {
    await loadIntegration();
  } catch {
    error.value = true;
  } finally {
    loading.value = false;
  }
});
</script>

<template>
  <SettingsLayout :is-loading="loading">
    <template #header>
      <BaseSettingsHeader
        :title="$t('STRIPE_INTEGRATION.TITLE')"
        :description="
          integration.enabled ? $t('STRIPE_INTEGRATION.DESCRIPTION') : ''
        "
        :back-button-label="$t('INTEGRATION_SETTINGS.HEADER')"
      />
    </template>
    <template #body>
      <div class="flex flex-col gap-6 w-full text-n-slate-12">
        <p v-if="error" role="alert" class="text-n-ruby-11">
          {{ $t('STRIPE_INTEGRATION.ERROR') }}
        </p>
        <p v-if="loaded && !available" role="status" class="text-n-slate-11">
          {{ $t('STRIPE_INTEGRATION.UNAVAILABLE') }}
        </p>
        <template v-if="loaded && account">
          <Button
            v-if="available && account.reauthorization_required"
            :label="$t('STRIPE_INTEGRATION.RECONNECT')"
            :disabled="busy"
            @click="connect"
          />
          <template v-if="available && captainStripeEnabled">
            <div
              class="flex flex-wrap items-center gap-x-4 gap-y-2 px-4 py-3 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
            >
              <img :src="STRIPE_LOGO" alt="Stripe" class="w-12 dark:hidden" />
              <img
                :src="STRIPE_LOGO_DARK"
                alt="Stripe"
                class="w-12 hidden dark:block"
              />
              <span class="text-body-main break-all text-n-slate-12">
                {{ account.account_id }}
              </span>
              <span class="text-body-main text-n-slate-11">
                {{
                  account.mode === 'live'
                    ? $t('STRIPE_INTEGRATION.LIVE')
                    : $t('STRIPE_INTEGRATION.SANDBOX')
                }}
              </span>
              <Label
                v-if="account.reauthorization_required"
                :label="$t('STRIPE_INTEGRATION.REAUTHORIZATION_REQUIRED')"
                color="amber"
                compact
              />
              <Label
                v-else
                :label="$t('STRIPE_INTEGRATION.CONNECTED')"
                color="teal"
                compact
              />
              <a
                :href="dashboardURL"
                target="_blank"
                rel="noopener noreferrer"
                class="text-sm ms-auto text-n-brand hover:underline"
              >
                {{ $t('STRIPE_INTEGRATION.OPEN_STRIPE') }}
              </a>
            </div>
            <SettingsToggleSection
              :header="$t('STRIPE_INTEGRATION.SIDEBAR.BILLING_CARD.TITLE')"
              :description="$t('STRIPE_INTEGRATION.SIDEBAR.BILLING_CARD.NOTE')"
              hide-toggle
            >
              <template #hiddenToggle>
                <Label
                  :label="$t('STRIPE_INTEGRATION.SIDEBAR.BILLING_CARD.VISIBLE')"
                  color="teal"
                  compact
                />
              </template>
            </SettingsToggleSection>
            <StripeCaptainSettings
              v-if="!account.reauthorization_required"
              :key="`${account.account_id}-${account.connected_at}`"
              @conflict="loadIntegration"
            />
          </template>
          <div v-else class="rounded-xl border border-n-weak bg-n-solid-1">
            <div
              class="flex flex-wrap items-center justify-between gap-4 p-6 border-b border-n-weak"
            >
              <div class="flex items-center gap-3">
                <img :src="STRIPE_LOGO" alt="Stripe" class="w-16 dark:hidden" />
                <img
                  :src="STRIPE_LOGO_DARK"
                  alt="Stripe"
                  class="w-16 hidden dark:block"
                />
                <span class="text-sm font-medium">{{
                  $t('STRIPE_INTEGRATION.ACCOUNT')
                }}</span>
              </div>
              <Label
                v-if="account.reauthorization_required"
                :label="$t('STRIPE_INTEGRATION.REAUTHORIZATION_REQUIRED')"
                color="amber"
                compact
              />
              <Label
                v-else
                :label="$t('STRIPE_INTEGRATION.CONNECTED')"
                color="teal"
                compact
              />
            </div>
            <dl
              class="grid grid-cols-1 sm:grid-cols-[10rem_1fr] gap-x-8 gap-y-3 p-6 text-sm m-0"
            >
              <dt class="text-n-slate-11">
                {{ $t('STRIPE_INTEGRATION.ACCOUNT_ID') }}
              </dt>
              <dd class="m-0 break-all font-mono text-xs self-center">
                {{ account.account_id }}
              </dd>
              <dt class="text-n-slate-11">
                {{ $t('STRIPE_INTEGRATION.ENVIRONMENT') }}
              </dt>
              <dd class="m-0">
                {{
                  account.mode === 'live'
                    ? $t('STRIPE_INTEGRATION.LIVE')
                    : $t('STRIPE_INTEGRATION.SANDBOX')
                }}
              </dd>
              <dt class="text-n-slate-11">
                {{ $t('STRIPE_INTEGRATION.CONNECTED_ON') }}
              </dt>
              <dd class="m-0">
                {{ formatNumericDate(new Date(account.connected_at)) }}
              </dd>
            </dl>
            <div class="px-6 pb-6">
              <a
                :href="dashboardURL"
                target="_blank"
                rel="noopener noreferrer"
                class="text-sm text-n-brand hover:underline"
              >
                {{ $t('STRIPE_INTEGRATION.OPEN_STRIPE') }}
              </a>
            </div>
          </div>
          <div
            v-if="captainStripeEnabled"
            class="flex flex-col gap-3 justify-between px-4 py-3 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak sm:flex-row sm:items-center"
          >
            <div class="flex flex-col gap-1 min-w-0">
              <span class="text-heading-3 text-n-slate-12">
                {{ $t('STRIPE_INTEGRATION.DISCONNECT_TITLE') }}
              </span>
              <p class="mb-0 text-body-main text-n-slate-11">
                {{
                  replaceInstallationName(
                    $t('STRIPE_INTEGRATION.DISCONNECT_NOTE')
                  )
                }}
              </p>
            </div>
            <Button
              :label="
                replaceInstallationName($t('STRIPE_INTEGRATION.DISCONNECT'))
              "
              :disabled="busy"
              size="sm"
              variant="outline"
              color="ruby"
              class="shrink-0"
              @click="disconnectDialogRef.open()"
            />
          </div>
          <div
            v-else
            class="flex flex-col sm:flex-row sm:items-center justify-between gap-4 rounded-xl border border-n-weak p-6"
          >
            <p class="m-0 text-sm text-n-slate-11 max-w-xl">
              {{
                replaceInstallationName(
                  $t('STRIPE_INTEGRATION.DISCONNECT_NOTE')
                )
              }}
            </p>
            <Button
              :label="
                replaceInstallationName($t('STRIPE_INTEGRATION.DISCONNECT'))
              "
              :disabled="busy"
              variant="outline"
              color="ruby"
              @click="disconnectDialogRef.open()"
            />
          </div>
          <Dialog
            ref="disconnectDialogRef"
            type="alert"
            :title="$t('STRIPE_INTEGRATION.DISCONNECT_TITLE')"
            :description="
              replaceInstallationName($t('STRIPE_INTEGRATION.DISCONNECT_NOTE'))
            "
            :confirm-button-label="
              replaceInstallationName($t('STRIPE_INTEGRATION.DISCONNECT'))
            "
            :is-loading="busy"
            :disable-close="busy"
            @confirm="confirmDisconnect"
          />
        </template>
        <div
          v-else-if="loaded && available"
          class="flex flex-col items-start justify-between lg:flex-row lg:items-center p-6 outline outline-n-container outline-1 bg-n-card rounded-xl gap-6"
        >
          <div
            class="flex items-start lg:items-center justify-start flex-1 m-0 gap-6 flex-col lg:flex-row"
          >
            <div
              class="flex h-16 w-16 items-center justify-center flex-shrink-0 rounded-md border border-n-weak shadow-sm bg-n-alpha-3 dark:bg-n-alpha-2"
            >
              <img :src="STRIPE_LOGO" alt="Stripe" class="w-12 dark:hidden" />
              <img
                :src="STRIPE_LOGO_DARK"
                alt="Stripe"
                class="w-12 hidden dark:block"
              />
            </div>
            <div>
              <h3 class="mb-1 text-heading-1 text-n-slate-12">
                {{ $t('STRIPE_INTEGRATION.TITLE') }}
              </h3>
              <p class="text-n-slate-11 text-body-main">
                {{ $t('STRIPE_INTEGRATION.DESCRIPTION') }}
              </p>
            </div>
          </div>
          <Button
            :label="$t('STRIPE_INTEGRATION.CONNECT')"
            :disabled="busy"
            faded
            blue
            @click="connect"
          />
        </div>
      </div>
    </template>
  </SettingsLayout>
</template>
