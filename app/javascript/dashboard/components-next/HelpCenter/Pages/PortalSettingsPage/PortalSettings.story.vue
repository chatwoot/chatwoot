<script setup>
import { onBeforeUnmount } from 'vue';
import { useRouter } from 'vue-router';
import { useStore } from 'vuex';
import PortalSettings from './PortalSettings.vue';

const store = useStore();
const router = useRouter();

const portal = {
  id: 1,
  name: 'Lumen Desk Help Center',
  slug: 'lumen-desk-help',
  color: '#2781F6',
  page_title: 'Lumen Desk Help Center',
  header_text: 'How can we help you today?',
  homepage_link: 'https://lumendesk.example.com',
  custom_domain: 'help.lumendesk.example.com',
  logo: { file_url: 'https://i.pravatar.cc/300' },
  ssl_settings: { status: 'active' },
  config: {
    layout: 'documentation',
    disable_search_indexing: false,
    social_profiles: { x: 'lumendesk', linkedin: 'company/lumen-desk' },
    footer_text: 'Lumen Desk B.V., Rotterdam',
    footer_columns: [
      {
        name: 'Product',
        links: [
          { label: 'Pricing', url: 'https://lumendesk.example.com/pricing' },
          { label: 'Changelog', url: 'https://lumendesk.example.com/changes' },
        ],
      },
    ],
  },
};

const portals = [portal];

store.commit('portals/clearPortals');
store.commit('portals/addPortalEntry', portal);
store.commit('portals/addPortalId', portal.slug);

router.addRoute({
  name: 'story_portal_settings',
  path: '/accounts/:accountId/portals/:portalSlug/settings',
  component: { render: () => null },
});
router.push({
  name: 'story_portal_settings',
  params: { accountId: 1, portalSlug: portal.slug },
});

onBeforeUnmount(() => router.replace('/'));
</script>

<template>
  <Story title="Pages/HelpCenter/PortalSettings" :layout="{ type: 'single' }">
    <Variant title="Default">
      <div class="w-full min-h-screen bg-n-background">
        <PortalSettings :portals="portals" :is-fetching="false" />
      </div>
    </Variant>
  </Story>
</template>
