<script setup>
import { ref, computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import { useMapGetter } from 'dashboard/composables/store';
import { useSessionVerification } from 'dashboard/composables/useSessionVerification';
import { useUISettings } from 'dashboard/composables/useUISettings';
import {
  isExternalLink,
  getHostNameFromURL,
  getMisleadingLinkTextHost,
} from 'dashboard/helper/URLHelper';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';

// A middle click opens a link in a new tab. Other auxclick buttons, like right click, open menus.
const MIDDLE_BUTTON = 1;

const { t } = useI18n();
const currentChat = useMapGetter('getSelectedChat');
const { isUnverifiedSession } = useSessionVerification(currentChat);
const { uiSettings, updateUISettings } = useUISettings();

const dialogRef = ref(null);
const link = ref({ url: '', text: '' });
const shouldTrustHost = ref(false);

// Hosts this agent chose to open without asking again.
const trustedHosts = computed(() => uiSettings.value.trusted_link_hosts || []);

const destinationHost = computed(() => getHostNameFromURL(link.value.url));
// The host stands out so the agent reads where the link goes, not just its path.
const urlParts = computed(() => {
  const { protocol, host, pathname, search, hash } = new URL(link.value.url);
  return {
    scheme: `${protocol}//`,
    host,
    rest: `${pathname}${search}${hash}`,
  };
});
const misleadingTextHost = computed(() =>
  getMisleadingLinkTextHost(link.value.text, link.value.url)
);

// Takes over a click or middle click on an external link while the visitor is unverified.
const interceptClick = event => {
  if (!isUnverifiedSession.value) return;
  if (event.type === 'auxclick' && event.button !== MIDDLE_BUTTON) return;

  const anchor = event.target.closest?.('a[href]');
  if (!anchor || !isExternalLink(anchor.href)) return;

  // Link text that names another site asks every time, even for a trusted host.
  const isMisleading = Boolean(
    getMisleadingLinkTextHost(anchor.textContent, anchor.href)
  );
  const host = getHostNameFromURL(anchor.href);
  if (trustedHosts.value.includes(host) && !isMisleading) return;

  event.preventDefault();
  link.value = { url: anchor.href, text: anchor.textContent };
  shouldTrustHost.value = false;
  dialogRef.value.open();
};

const copyLink = async () => {
  await copyTextToClipboard(link.value.url);
  useAlert(t('CONVERSATION.UNVERIFIED_LINK.COPIED'));
};

const openLink = () => {
  if (shouldTrustHost.value) {
    updateUISettings({
      trusted_link_hosts: [...trustedHosts.value, destinationHost.value],
    });
  }
  window.open(link.value.url, '_blank', 'noopener,noreferrer');
  dialogRef.value.close();
};

defineExpose({ interceptClick });
</script>

<template>
  <Dialog
    ref="dialogRef"
    width="md"
    :title="$t('CONVERSATION.UNVERIFIED_LINK.TITLE')"
    :description="$t('CONVERSATION.UNVERIFIED_LINK.DESCRIPTION')"
    :confirm-button-label="
      $t('CONVERSATION.UNVERIFIED_LINK.CONFIRM', { domain: destinationHost })
    "
    @confirm="openLink"
  >
    <div v-if="link.url" class="flex flex-col gap-2">
      <p
        v-if="misleadingTextHost"
        class="flex items-start gap-2 m-0 text-body-main text-n-amber-11"
      >
        <span class="i-lucide-triangle-alert size-4 mt-0.5 flex-shrink-0" />
        <span class="min-w-0 [overflow-wrap:anywhere]">
          {{
            $t('CONVERSATION.UNVERIFIED_LINK.TEXT_MISMATCH', {
              shown: misleadingTextHost,
              destination: destinationHost,
            })
          }}
        </span>
      </p>
      <div
        class="flex items-start gap-2 py-1.5 ps-3 pe-1.5 rounded-lg bg-n-alpha-1"
      >
        <p
          class="flex-1 min-w-0 m-0 py-0.5 max-h-24 overflow-y-auto text-body-main break-all"
        >
          <span class="text-n-slate-10">{{ urlParts.scheme }}</span>
          <span class="font-medium text-n-slate-12">{{ urlParts.host }}</span>
          <span class="text-n-slate-10">{{ urlParts.rest }}</span>
        </p>
        <NextButton
          v-tooltip.top="$t('CONVERSATION.UNVERIFIED_LINK.COPY')"
          type="button"
          ghost
          xs
          slate
          icon="i-lucide-copy"
          class="flex-shrink-0"
          :aria-label="$t('CONVERSATION.UNVERIFIED_LINK.COPY')"
          @click="copyLink"
        />
      </div>
      <label
        v-if="!misleadingTextHost"
        class="flex items-start gap-2 mt-1 text-body-main text-n-slate-11 cursor-pointer"
      >
        <Checkbox v-model="shouldTrustHost" class="flex-shrink-0 mt-0.5" />
        <span class="min-w-0 [overflow-wrap:anywhere]">
          {{
            $t('CONVERSATION.UNVERIFIED_LINK.DONT_ASK_AGAIN', {
              domain: destinationHost,
            })
          }}
        </span>
      </label>
    </div>
  </Dialog>
</template>
