<script>
import { mapGetters } from 'vuex';
import ConversationHeader from './ConversationHeader.vue';
import DashboardAppFrame from '../DashboardApp/Frame.vue';
import EmptyState from './EmptyState/EmptyState.vue';
import MessagesView from './MessagesView.vue';
import WooCommerceOrdersTab from './WooCommerceOrdersTab.vue';

export default {
  components: {
    ConversationHeader,
    DashboardAppFrame,
    EmptyState,
    MessagesView,
    WooCommerceOrdersTab,
  },
  props: {
    inboxId: {
      type: [Number, String],
      default: '',
      required: false,
    },
    isInboxView: {
      type: Boolean,
      default: false,
    },
    isContactPanelOpen: {
      type: Boolean,
      default: true,
    },
    isOnExpandedLayout: {
      type: Boolean,
      default: true,
    },
  },
  data() {
    return { activeIndex: 0 };
  },
  computed: {
    ...mapGetters({
      currentChat: 'getSelectedChat',
      dashboardApps: 'dashboardApps/getRecords',
    }),
    woocommerceIntegration() {
      return this.$store.getters['integrations/getIntegration']('woocommerce');
    },
    dashboardAppTabs() {
      const tabs = [
        {
          key: 'messages',
          index: 0,
          name: this.$t('CONVERSATION.DASHBOARD_APP_TAB_MESSAGES'),
        },
      ];
      if (this.woocommerceIntegration.enabled) {
        tabs.push({
          key: 'woocommerce-orders',
          index: tabs.length,
          name: this.$t('CONVERSATION.WOOCOMMERCE_ORDERS_TAB'),
        });
      }
      this.dashboardApps.forEach(dashboardApp => {
        tabs.push({
          key: `dashboard-${dashboardApp.id}`,
          index: tabs.length,
          name: dashboardApp.title,
        });
      });
      return tabs;
    },
    dashboardAppIndexOffset() {
      return this.woocommerceIntegration.enabled ? 2 : 1;
    },
    isWooCommerceOrdersTabActive() {
      return (
        this.woocommerceIntegration.enabled &&
        this.activeIndex === 1 &&
        this.currentChat.id
      );
    },
    showConversationTabs() {
      return Boolean(
        this.currentChat.id &&
          (this.dashboardApps.length || this.woocommerceIntegration.enabled)
      );
    },
    contactId() {
      return this.currentChat.meta?.sender?.id;
    },
    showContactPanel() {
      return this.isContactPanelOpen && this.currentChat.id;
    },
  },
  watch: {
    'currentChat.inbox_id': {
      immediate: true,
      handler() {
        if (this.currentChat.inbox_id && this.currentChat.id) {
          this.$store.dispatch('inboxAssignableAgents/fetch', {
            inboxIds: [this.currentChat.inbox_id],
            includeAIAssignees: true,
          });
        }
      },
    },
    'currentChat.id'() {
      this.fetchLabels();
      this.activeIndex = 0;
    },
  },
  mounted() {
    this.fetchLabels();
    this.$store.dispatch('dashboardApps/get');
    this.$store.dispatch('integrations/get');
  },
  methods: {
    fetchLabels() {
      if (!this.currentChat.id) {
        return;
      }
      this.$store.dispatch('conversationLabels/get', this.currentChat.id);
    },
    onDashboardAppTabChange(index) {
      this.activeIndex = index;
    },
  },
};
</script>

<template>
  <div
    class="conversation-details-wrap flex flex-col min-w-0 w-full bg-n-surface-1 relative"
    :class="{
      'border-l rtl:border-l-0 rtl:border-r border-n-weak': !isOnExpandedLayout,
    }"
  >
    <ConversationHeader
      v-if="currentChat.id"
      :chat="currentChat"
      :show-back-button="isOnExpandedLayout && !isInboxView"
      :class="{
        'border-b border-b-n-weak !pt-2':
          !dashboardApps.length && !woocommerceIntegration.enabled,
      }"
    />
    <woot-tabs
      v-if="showConversationTabs"
      :index="activeIndex"
      class="h-10"
      @change="onDashboardAppTabChange"
    >
      <woot-tabs-item
        v-for="tab in dashboardAppTabs"
        :key="tab.key"
        :index="tab.index"
        :name="tab.name"
        :show-badge="false"
        is-compact
      />
    </woot-tabs>
    <div v-show="!activeIndex" class="flex h-full min-h-0 m-0">
      <MessagesView
        v-if="currentChat.id"
        :inbox-id="inboxId"
        :is-inbox-view="isInboxView"
      />
      <EmptyState
        v-if="!currentChat.id && !isInboxView"
        :is-on-expanded-layout="isOnExpandedLayout"
      />
      <slot />
    </div>
    <div
      v-if="isWooCommerceOrdersTabActive && contactId"
      class="flex h-full min-h-0 m-0"
    >
      <WooCommerceOrdersTab
        class="flex-grow w-full min-w-0 h-full overflow-y-auto"
        :contact-id="contactId"
      />
    </div>
    <DashboardAppFrame
      v-for="(dashboardApp, index) in dashboardApps"
      v-show="activeIndex - dashboardAppIndexOffset === index"
      :key="currentChat.id + '-' + dashboardApp.id"
      :is-visible="activeIndex - dashboardAppIndexOffset === index"
      :config="dashboardApps[index].content"
      :position="index"
      :current-chat="currentChat"
    />
  </div>
</template>
