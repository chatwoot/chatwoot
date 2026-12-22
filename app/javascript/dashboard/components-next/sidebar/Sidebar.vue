<script setup>
import { h, ref, computed, onMounted, watch } from 'vue';
import { provideSidebarContext, useSidebarResize } from './provider';
import { useAccount } from 'dashboard/composables/useAccount';
import { useConfig } from 'dashboard/composables/useConfig';
import { useMapGetter } from 'dashboard/composables/store';
import { useStore } from 'vuex';
import { useI18n } from 'vue-i18n';
import { useSidebarKeyboardShortcuts } from './useSidebarKeyboardShortcuts';
import { usePipelinesStore } from 'dashboard/stores/pipelines';
import { vOnClickOutside } from '@vueuse/components';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { useWindowSize, useEventListener } from '@vueuse/core';

import Button from 'dashboard/components-next/button/Button.vue';
import SidebarGroup from './SidebarGroup.vue';
import SidebarProfileMenu from './SidebarProfileMenu.vue';
import Logo from 'next/icon/Logo.vue';

const props = defineProps({
  isMobileSidebarOpen: {
    type: Boolean,
    default: false,
  },
});

const emit = defineEmits([
  'closeKeyShortcutModal',
  'openKeyShortcutModal',
  'showCreateAccountModal',
  'closeMobileSidebar',
]);

const { accountScopedRoute, isOnChatwootCloud } = useAccount();

const CONVERSATION_LIST_PAGES = ['home', 'inbox_conversation'];

const conversationListRoute = query => accountScopedRoute('home', {}, query);

const FOLDER_PAGES = ['folder_conversations', 'conversations_through_folders'];

const isMineScope = currentRoute =>
  CONVERSATION_LIST_PAGES.includes(currentRoute.name) &&
  currentRoute.query.scope === 'mine';

const isConversationsPage = currentRoute =>
  FOLDER_PAGES.includes(currentRoute.name) ||
  (CONVERSATION_LIST_PAGES.includes(currentRoute.name) &&
    currentRoute.query.scope !== 'mine');
const { isEnterprise } = useConfig();
const store = useStore();
const pipelinesStore = usePipelinesStore();

// Calls run on the enterprise-only API (cloud runs enterprise); hide the entry
// on community so it doesn't lead to a dashboard/CTA the backend can't serve.
const isCallsAvailable = computed(
  () => isOnChatwootCloud.value || isEnterprise
);

const SHOW_TEKOMI_MENU = true;
const { t } = useI18n();

const isRTL = useMapGetter('accounts/isRTL');
const globalConfig = useMapGetter('globalConfig/get');
const currentUserAvailability = useMapGetter('getCurrentUserAvailability');

const AVAILABILITY_COLORS = {
  online: 'bg-n-teal-9 animate-pulse',
  busy: 'bg-n-amber-9',
  offline: 'bg-n-slate-9',
};

const availabilityColor = computed(
  () => AVAILABILITY_COLORS[currentUserAvailability.value]
);

const availabilityLabel = computed(() =>
  t(
    `PROFILE_SETTINGS.FORM.AVAILABILITY.STATUS.${currentUserAvailability.value.toUpperCase()}`
  )
);

// Tenant branding can recolor the sidebar. The colors arrive as CSS variables on
// <html>; here they replace the dark theme tokens the sidebar's children read.
const sidebarColorClasses = computed(() => [
  globalConfig.value.sidebarColorRgb
    ? '[--solid-3:var(--sidebar-color)] [--background-color:var(--sidebar-color)] [--button-color:var(--sidebar-color)]'
    : '[--solid-3:11_42_68] [--background-color:11_42_68] dark:[--solid-3:11_22_38] dark:[--background-color:11_22_38]',
  globalConfig.value.sidebarTextColorRgb &&
    '[--slate-9:var(--sidebar-text-color)] [--slate-10:var(--sidebar-text-color)] [--slate-11:var(--sidebar-text-color)] [--slate-12:var(--sidebar-text-color)]',
]);

const { width: windowWidth } = useWindowSize();
const isMobile = computed(() => windowWidth.value < 768);

const accountId = useMapGetter('getCurrentAccountId');
const currentUserId = useMapGetter('getCurrentUserID');
const isFeatureEnabledonAccount = useMapGetter(
  'accounts/isFeatureEnabledonAccount'
);

const hasAdvancedAssignment = computed(() => {
  return isFeatureEnabledonAccount.value(
    accountId.value,
    FEATURE_FLAGS.ADVANCED_ASSIGNMENT
  );
});

const hasConversationUnreadCounts = computed(() => {
  return isFeatureEnabledonAccount.value(
    accountId.value,
    FEATURE_FLAGS.CONVERSATION_UNREAD_COUNTS
  );
});

const hasCrmDeals = computed(() => {
  return isFeatureEnabledonAccount.value(
    accountId.value,
    FEATURE_FLAGS.CRM_DEALS
  );
});

const hasDataImport = computed(() => {
  return isFeatureEnabledonAccount.value(
    accountId.value,
    FEATURE_FLAGS.DATA_IMPORT
  );
});

const fetchConversationUnreadCounts = ([currentAccountId, isEnabled]) => {
  if (!currentAccountId) return;

  if (!isEnabled) {
    store.dispatch('conversationUnreadCounts/clear');
    return;
  }

  store.dispatch('conversationUnreadCounts/get');
};

const fetchSidebarSortPreferences = ([currentAccountId, userId]) => {
  if (!currentAccountId || !userId) return;
  store.dispatch('sidebarSortPreferences/initialize');
};

const toggleShortcutModalFn = show => {
  if (show) {
    emit('openKeyShortcutModal');
  } else {
    emit('closeKeyShortcutModal');
  }
};

useSidebarKeyboardShortcuts(toggleShortcutModalFn);

const expandedItem = ref(null);

const setExpandedItem = name => {
  expandedItem.value = expandedItem.value === name ? null : name;
};

const {
  sidebarWidth,
  isCollapsed,
  setSidebarWidth,
  saveWidth,
  snapToCollapsed,
  snapToExpanded,
  COLLAPSED_THRESHOLD,
} = useSidebarResize();

// On mobile, sidebar is always expanded (flyout mode)
const isEffectivelyCollapsed = computed(
  () => !isMobile.value && isCollapsed.value
);

// Resize handle logic
const isResizing = ref(false);
const startX = ref(0);
const startWidth = ref(0);

provideSidebarContext({
  expandedItem,
  setExpandedItem,
  isCollapsed: isEffectivelyCollapsed,
  sidebarWidth,
  isResizing,
});

// Get clientX from mouse or touch event
const getClientX = event =>
  event.touches ? event.touches[0].clientX : event.clientX;

const onResizeStart = event => {
  isResizing.value = true;
  startX.value = getClientX(event);
  startWidth.value = sidebarWidth.value;
  Object.assign(document.body.style, {
    cursor: 'col-resize',
    userSelect: 'none',
  });
  // Prevent default to avoid scrolling on touch
  event.preventDefault();
};

const onResizeMove = event => {
  if (!isResizing.value) return;

  const delta = isRTL.value
    ? startX.value - getClientX(event)
    : getClientX(event) - startX.value;
  setSidebarWidth(startWidth.value + delta);
};

const onResizeEnd = () => {
  if (!isResizing.value) return;

  isResizing.value = false;
  Object.assign(document.body.style, { cursor: '', userSelect: '' });

  // Snap to collapsed state if below threshold
  if (sidebarWidth.value < COLLAPSED_THRESHOLD) {
    snapToCollapsed();
  } else {
    saveWidth();
  }
};

const onResizeHandleDoubleClick = () => {
  if (isCollapsed.value) snapToExpanded();
  else snapToCollapsed();
};

// Support both mouse and touch events
useEventListener(document, 'mousemove', onResizeMove);
useEventListener(document, 'mouseup', onResizeEnd);
useEventListener(document, 'touchmove', onResizeMove, { passive: false });
useEventListener(document, 'touchend', onResizeEnd);

const labels = useMapGetter('labels/getLabelsOnSidebar');
const contactCustomViews = useMapGetter('customViews/getContactCustomViews');

onMounted(() => {
  store.dispatch('labels/get');
  store.dispatch('inboxes/get');
  store.dispatch('teams/get');
  store.dispatch('attributes/get');
  store.dispatch('customViews/get', 'conversation');
  store.dispatch('customViews/get', 'contact');
});

watch([accountId, hasConversationUnreadCounts], fetchConversationUnreadCounts, {
  immediate: true,
});

watch([accountId, currentUserId], fetchSidebarSortPreferences, {
  immediate: true,
});

watch(
  [accountId, hasCrmDeals],
  ([currentAccountId, isEnabled]) => {
    if (currentAccountId && isEnabled) pipelinesStore.fetch();
  },
  { immediate: true }
);

const closeMobileSidebar = () => {
  if (!props.isMobileSidebarOpen) return;
  emit('closeMobileSidebar');
};

const newReportRoutes = () => [
  {
    name: 'Reports Agent',
    label: t('SIDEBAR.REPORTS_AGENT'),
    to: accountScopedRoute('agent_reports_index'),
    activeOn: ['agent_reports_show'],
  },
  {
    name: 'Reports Label',
    label: t('SIDEBAR.REPORTS_LABEL'),
    to: accountScopedRoute('label_reports_index'),
  },
  {
    name: 'Reports Inbox',
    label: t('SIDEBAR.REPORTS_INBOX'),
    to: accountScopedRoute('inbox_reports_index'),
    activeOn: ['inbox_reports_show'],
  },
  {
    name: 'Reports Team',
    label: t('SIDEBAR.REPORTS_TEAM'),
    to: accountScopedRoute('team_reports_index'),
    activeOn: ['team_reports_show'],
  },
];

const reportRoutes = computed(() => newReportRoutes());

const menuItems = computed(() => {
  return [
    {
      name: 'Home',
      label: t('SIDEBAR.HOME'),
      icon: 'i-lucide-house',
      to: accountScopedRoute('account_home'),
      activeOn: ['account_home'],
    },
    {
      name: 'Inbox',
      label: t('SIDEBAR.INBOX'),
      icon: 'i-lucide-inbox',
      to: conversationListRoute({ scope: 'mine' }),
      matchRoute: isMineScope,
      getterKeys: { count: 'conversationUnreadCounts/getMineUnreadCount' },
    },
    {
      name: 'Conversation',
      label: t('SIDEBAR.CONVERSATIONS'),
      icon: 'i-lucide-message-circle',
      to: conversationListRoute(),
      matchRoute: isConversationsPage,
      getterKeys: { count: 'conversationUnreadCounts/getAllUnreadCount' },
    },
    ...(SHOW_TEKOMI_MENU
      ? [
          {
            name: 'Tekomi',
            icon: 'i-woot-tekomi',
            iconColor: 'text-n-teal-11',
            label: t('SIDEBAR.TEKOMI'),
            activeOn: ['tekomi_assistants_create_index'],
            children: [
              {
                name: 'Overview',
                label: t('SIDEBAR.TEKOMI_OVERVIEW'),
                activeOn: ['tekomi_assistants_overview_index'],
                to: accountScopedRoute('tekomi_assistants_index', {
                  navigationPath: 'tekomi_assistants_overview_index',
                }),
              },
              {
                name: 'FAQs',
                label: t('SIDEBAR.TEKOMI_RESPONSES'),
                activeOn: [
                  'tekomi_assistants_responses_index',
                  'tekomi_assistants_faq_suggestions',
                ],
                to: accountScopedRoute('tekomi_assistants_index', {
                  navigationPath: 'tekomi_assistants_responses_index',
                }),
              },
              {
                name: 'Documents',
                label: t('SIDEBAR.TEKOMI_DOCUMENTS'),
                activeOn: ['tekomi_assistants_documents_index'],
                to: accountScopedRoute('tekomi_assistants_index', {
                  navigationPath: 'tekomi_assistants_documents_index',
                }),
              },
              {
                name: 'Scenarios',
                label: t('SIDEBAR.TEKOMI_SCENARIOS'),
                activeOn: ['tekomi_assistants_scenarios_index'],
                to: accountScopedRoute('tekomi_assistants_index', {
                  navigationPath: 'tekomi_assistants_scenarios_index',
                }),
              },
              {
                name: 'Playground',
                label: t('SIDEBAR.TEKOMI_PLAYGROUND'),
                activeOn: ['tekomi_assistants_playground_index'],
                to: accountScopedRoute('tekomi_assistants_index', {
                  navigationPath: 'tekomi_assistants_playground_index',
                }),
              },
              {
                name: 'Inboxes',
                label: t('SIDEBAR.TEKOMI_INBOXES'),
                activeOn: ['tekomi_assistants_inboxes_index'],
                to: accountScopedRoute('tekomi_assistants_index', {
                  navigationPath: 'tekomi_assistants_inboxes_index',
                }),
              },
              {
                name: 'Tools',
                label: t('SIDEBAR.TEKOMI_TOOLS'),
                activeOn: ['tekomi_tools_index'],
                to: accountScopedRoute('tekomi_assistants_index', {
                  navigationPath: 'tekomi_tools_index',
                }),
              },
              {
                name: 'ConversationAnalysis',
                label: t('SIDEBAR.TEKOMI_CONVERSATION_ANALYSIS'),
                activeOn: ['tekomi_conversation_analysis_index'],
                to: accountScopedRoute('tekomi_conversation_analysis_index'),
              },
              {
                name: 'Settings',
                label: t('SIDEBAR.TEKOMI_SETTINGS'),
                activeOn: [
                  'tekomi_assistants_settings_index',
                  'tekomi_assistants_settings_system_index',
                  'tekomi_assistants_settings_audience_index',
                  'tekomi_assistants_settings_schedule_index',
                  'tekomi_assistants_guidelines_index',
                  'tekomi_assistants_guardrails_index',
                ],
                to: accountScopedRoute('tekomi_assistants_index', {
                  navigationPath: 'tekomi_assistants_settings_index',
                }),
              },
            ],
          },
        ]
      : []),
    ...(hasCrmDeals.value
      ? [
          {
            name: 'Deals',
            label: t('SIDEBAR.DEALS'),
            icon: 'i-lucide-square-kanban',
            activeOn: ['deals_dashboard_index', 'deals_show'],
            children: pipelinesStore.records.map(pipeline => ({
              name: `pipeline-${pipeline.id}`,
              label: pipeline.name,
              to: accountScopedRoute('deals_pipeline_index', {
                pipelineId: pipeline.id,
              }),
              activeOn: ['deals_pipeline_index'],
            })),
          },
        ]
      : []),
    ...(isCallsAvailable.value
      ? [
          {
            name: 'Calls',
            label: t('SIDEBAR.CALLS'),
            icon: 'i-lucide-phone',
            to: accountScopedRoute('calls_dashboard_index'),
            activeOn: ['calls_dashboard_index'],
          },
        ]
      : []),
    {
      name: 'Contacts',
      label: t('SIDEBAR.CONTACTS'),
      icon: 'i-lucide-contact',
      children: [
        {
          name: 'All Contacts',
          label: t('SIDEBAR.ALL_CONTACTS'),
          to: accountScopedRoute(
            'contacts_dashboard_index',
            {},
            { page: 1, search: undefined }
          ),
          activeOn: ['contacts_dashboard_index', 'contacts_edit'],
        },
        {
          name: 'Active',
          label: t('SIDEBAR.ACTIVE'),
          to: accountScopedRoute('contacts_dashboard_active'),
          activeOn: ['contacts_dashboard_active'],
        },
        {
          name: 'CRM Directory',
          label: t('SIDEBAR.CRM_DIRECTORY'),
          icon: 'i-lucide-building-2',
          to: accountScopedRoute('crm_directory_index'),
          activeOn: ['crm_directory_index'],
        },
        {
          name: 'Segments',
          icon: 'i-lucide-group',
          label: t('SIDEBAR.CUSTOM_VIEWS_SEGMENTS'),
          collapsible: true,
          showTreeLine: true,
          children: contactCustomViews.value.map(view => ({
            name: `${view.name}-${view.id}`,
            label: view.name,
            to: accountScopedRoute(
              'contacts_dashboard_segments_index',
              { segmentId: view.id },
              { page: 1 }
            ),
            activeOn: [
              'contacts_dashboard_segments_index',
              'contacts_edit_segment',
            ],
          })),
        },
        {
          name: 'Tagged With',
          icon: 'i-lucide-tag',
          label: t('SIDEBAR.TAGGED_WITH'),
          collapsible: true,
          showTreeLine: true,
          children: labels.value.map(label => ({
            name: `${label.title}-${label.id}`,
            label: label.title,
            icon: h('span', {
              class: `size-[8px] rounded-sm`,
              style: { backgroundColor: label.color },
            }),
            to: accountScopedRoute(
              'contacts_dashboard_labels_index',
              { label: label.title },
              { page: 1, search: undefined }
            ),
            activeOn: [
              'contacts_dashboard_labels_index',
              'contacts_edit_label',
            ],
          })),
        },
      ],
    },
    {
      name: 'Companies',
      label: t('SIDEBAR.COMPANIES'),
      icon: 'i-lucide-building-2',
      children: [
        {
          name: 'All Companies',
          label: t('SIDEBAR.ALL_COMPANIES'),
          to: accountScopedRoute(
            'companies_dashboard_index',
            {},
            { page: 1, search: undefined }
          ),
          activeOn: ['companies_dashboard_index', 'companies_dashboard_show'],
        },
      ],
    },
    {
      name: 'Reports',
      label: t('SIDEBAR.REPORTS'),
      icon: 'i-lucide-chart-spline',
      children: [
        {
          name: 'Report Overview',
          label: t('SIDEBAR.REPORTS_OVERVIEW'),
          to: accountScopedRoute('account_overview_reports'),
        },
        {
          name: 'Report Conversation',
          label: t('SIDEBAR.REPORTS_CONVERSATION'),
          to: accountScopedRoute('conversation_reports'),
        },
        {
          name: 'Reports Phone Calls',
          label: t('SIDEBAR.REPORTS_PHONE_CALLS'),
          to: accountScopedRoute('phone_call_reports'),
        },
        {
          name: 'Reports Conversation Emotions',
          label: t('SIDEBAR.REPORTS_CONVERSATION_EMOTIONS'),
          to: accountScopedRoute('conversation_emotion_reports'),
        },
        ...reportRoutes.value,
        {
          name: 'Reports CSAT',
          label: t('SIDEBAR.CSAT'),
          to: accountScopedRoute('csat_reports'),
        },
        {
          name: 'Reports SLA',
          label: t('SIDEBAR.REPORTS_SLA'),
          to: accountScopedRoute('sla_reports'),
        },
        {
          name: 'Reports Ticket Board',
          label: t('SIDEBAR.REPORTS_TICKET_BOARD'),
          to: accountScopedRoute('ticket_board_reports'),
        },
        {
          name: 'Reports Bot',
          label: t('SIDEBAR.REPORTS_BOT'),
          to: accountScopedRoute('bot_reports'),
        },
      ],
    },
    {
      name: 'Team Monitoring',
      label: t('SIDEBAR.TEAM_MONITORING'),
      icon: 'i-lucide-gauge',
      to: accountScopedRoute('team_monitoring_index'),
    },
    {
      name: 'Campaigns',
      label: t('SIDEBAR.CAMPAIGNS'),
      icon: 'i-lucide-megaphone',
      children: [
        {
          name: 'Live chat',
          label: t('SIDEBAR.LIVE_CHAT'),
          to: accountScopedRoute('campaigns_livechat_index'),
        },
        {
          name: 'SMS',
          label: t('SIDEBAR.SMS'),
          to: accountScopedRoute('campaigns_sms_index'),
        },
        {
          name: 'WhatsApp',
          label: t('SIDEBAR.WHATSAPP'),
          to: accountScopedRoute('campaigns_whatsapp_index'),
        },
        {
          name: 'Zalo ZBS',
          label: t('SIDEBAR.ZALO_ZBS'),
          to: accountScopedRoute('campaigns_zbs_index'),
        },
        {
          name: 'Zalo ZBS usage',
          label: t('SIDEBAR.ZALO_ZBS_USAGE'),
          to: accountScopedRoute('campaigns_zbs_usage'),
        },
        {
          name: 'Zalo ZBS templates',
          label: t('SIDEBAR.ZALO_ZBS_TEMPLATES'),
          to: accountScopedRoute('campaigns_zbs_templates'),
          activeOn: [
            'campaigns_zbs_templates',
            'campaigns_zbs_template_new',
            'campaigns_zbs_template_edit',
          ],
        },
      ],
    },
    {
      name: 'Portals',
      label: t('SIDEBAR.HELP_CENTER.TITLE'),
      icon: 'i-lucide-library-big',
      children: [
        {
          name: 'Articles',
          label: t('SIDEBAR.HELP_CENTER.ARTICLES'),
          activeOn: [
            'portals_articles_index',
            'portals_articles_new',
            'portals_articles_edit',
          ],
          to: accountScopedRoute('portals_index', {
            navigationPath: 'portals_articles_index',
          }),
        },
        {
          name: 'Categories',
          label: t('SIDEBAR.HELP_CENTER.CATEGORIES'),
          activeOn: [
            'portals_categories_index',
            'portals_categories_articles_index',
            'portals_categories_articles_edit',
          ],
          to: accountScopedRoute('portals_index', {
            navigationPath: 'portals_categories_index',
          }),
        },
        {
          name: 'Locales',
          label: t('SIDEBAR.HELP_CENTER.LOCALES'),
          activeOn: ['portals_locales_index'],
          to: accountScopedRoute('portals_index', {
            navigationPath: 'portals_locales_index',
          }),
        },
        {
          name: 'Settings',
          label: t('SIDEBAR.HELP_CENTER.SETTINGS'),
          activeOn: ['portals_settings_index'],
          to: accountScopedRoute('portals_index', {
            navigationPath: 'portals_settings_index',
          }),
        },
      ],
    },
    {
      name: 'User Guide',
      label: t('SIDEBAR.USER_GUIDE'),
      icon: 'i-lucide-circle-help',
      to: accountScopedRoute('user_guide_index'),
    },
    {
      name: 'Settings',
      label: t('SIDEBAR.SETTINGS'),
      icon: 'i-lucide-bolt',
      children: [
        {
          name: 'Settings Account Settings',
          label: t('SIDEBAR.ACCOUNT_SETTINGS'),
          icon: 'i-lucide-briefcase',
          iconColor: 'text-n-amber-10',
          to: accountScopedRoute('general_settings_index'),
        },
        {
          name: 'Settings Tekomi',
          label: t('SIDEBAR.TEKOMI_AI'),
          icon: 'i-woot-tekomi',
          iconColor: 'text-n-brand',
          to: accountScopedRoute('tekomi_settings_index'),
        },
        {
          name: 'Settings Agents',
          label: t('SIDEBAR.AGENTS'),
          icon: 'i-lucide-square-user',
          iconColor: 'text-n-blue-10',
          to: accountScopedRoute('agent_list'),
        },
        {
          name: 'Settings Teams',
          label: t('SIDEBAR.TEAMS'),
          icon: 'i-lucide-users',
          iconColor: 'text-n-teal-10',
          activeOn: [
            'settings_teams_list',
            'settings_teams_new',
            'settings_teams_finish',
            'settings_teams_add_agents',
            'settings_teams_show',
            'settings_teams_edit',
            'settings_teams_edit_members',
            'settings_teams_edit_finish',
          ],
          to: accountScopedRoute('settings_teams_list'),
        },
        ...(hasAdvancedAssignment.value
          ? [
              {
                name: 'Settings Agent Assignment',
                label: t('SIDEBAR.AGENT_ASSIGNMENT'),
                icon: 'i-lucide-user-cog',
                iconColor: 'text-n-iris-10',
                activeOn: [
                  'assignment_policy_index',
                  'agent_assignment_policy_index',
                  'agent_assignment_policy_create',
                  'agent_assignment_policy_edit',
                  'agent_capacity_policy_index',
                  'agent_capacity_policy_create',
                  'agent_capacity_policy_edit',
                ],
                to: accountScopedRoute('assignment_policy_index'),
              },
            ]
          : []),
        {
          name: 'Settings Inboxes',
          label: t('SIDEBAR.INBOXES'),
          icon: 'i-lucide-inbox',
          iconColor: 'text-n-violet-10',
          activeOn: [
            'settings_inbox_list',
            'settings_inbox_show',
            'settings_inbox_new',
            'settings_inbox_finish',
            'settings_inboxes_page_channel',
            'settings_inboxes_add_agents',
          ],
          to: accountScopedRoute('settings_inbox_list'),
        },
        {
          name: 'Settings Templates',
          label: t('SIDEBAR.WHATSAPP_TEMPLATES'),
          icon: 'i-lucide-layout-template',
          iconColor: 'text-n-amber-10',
          to: accountScopedRoute('settings_templates'),
        },
        {
          name: 'Settings Labels',
          label: t('SIDEBAR.LABELS'),
          icon: 'i-lucide-tags',
          iconColor: 'text-n-ruby-10',
          to: accountScopedRoute('labels_list'),
        },
        {
          name: 'Settings Custom Attributes',
          label: t('SIDEBAR.CUSTOM_ATTRIBUTES'),
          icon: 'i-lucide-code',
          iconColor: 'text-n-blue-10',
          to: accountScopedRoute('attributes_list'),
        },
        {
          name: 'Settings Automation',
          label: t('SIDEBAR.AUTOMATION'),
          icon: 'i-lucide-repeat',
          iconColor: 'text-n-teal-10',
          to: accountScopedRoute('automation_list'),
        },
        {
          name: 'Settings Agent Bots',
          label: t('SIDEBAR.AGENT_BOTS'),
          icon: 'i-lucide-bot',
          iconColor: 'text-n-violet-10',
          to: accountScopedRoute('agent_bots'),
        },
        {
          name: 'Settings Macros',
          label: t('SIDEBAR.MACROS'),
          icon: 'i-lucide-toy-brick',
          iconColor: 'text-n-iris-10',
          to: accountScopedRoute('macros_wrapper'),
        },
        {
          name: 'Settings Canned Responses',
          label: t('SIDEBAR.CANNED_RESPONSES'),
          icon: 'i-lucide-message-square-quote',
          iconColor: 'text-n-amber-10',
          to: accountScopedRoute('canned_list'),
        },
        {
          name: 'Settings Integrations',
          label: t('SIDEBAR.INTEGRATIONS'),
          icon: 'i-lucide-blocks',
          iconColor: 'text-n-ruby-10',
          to: accountScopedRoute('settings_applications'),
        },
        ...(hasDataImport.value
          ? [
              {
                name: 'Settings Data',
                label: t('SIDEBAR.DATA'),
                icon: 'i-lucide-database',
                iconColor: 'text-n-blue-10',
                to: accountScopedRoute('settings_data_imports'),
              },
            ]
          : []),
        {
          name: 'Settings Audit Logs',
          label: t('SIDEBAR.AUDIT_LOGS'),
          icon: 'i-lucide-briefcase',
          iconColor: 'text-n-teal-10',
          to: accountScopedRoute('auditlogs_list'),
        },
        {
          name: 'Settings Custom Roles',
          label: t('SIDEBAR.CUSTOM_ROLES'),
          icon: 'i-lucide-shield-plus',
          iconColor: 'text-n-violet-10',
          to: accountScopedRoute('custom_roles_list'),
        },
        {
          name: 'Settings Sla',
          label: t('SIDEBAR.SLA'),
          icon: 'i-lucide-clock-alert',
          iconColor: 'text-n-iris-10',
          to: accountScopedRoute('sla_list'),
        },
        {
          name: 'Conversation Workflow',
          label: t('SIDEBAR.CONVERSATION_WORKFLOW'),
          icon: 'i-lucide-workflow',
          iconColor: 'text-n-amber-10',
          to: accountScopedRoute('conversation_workflow_index'),
        },
        {
          name: 'Settings Pipelines',
          label: t('SIDEBAR.PIPELINES'),
          icon: 'i-lucide-square-kanban',
          iconColor: 'text-n-ruby-10',
          to: accountScopedRoute('settings_pipelines_index'),
        },
        {
          name: 'Settings Ticket Sources',
          label: t('SIDEBAR.TICKET_SOURCES'),
          icon: 'i-lucide-plug-zap',
          iconColor: 'text-n-teal-10',
          to: accountScopedRoute('settings_ticket_sources_index'),
        },
        {
          name: 'Settings Security',
          label: t('SIDEBAR.SECURITY'),
          icon: 'i-lucide-shield',
          iconColor: 'text-n-blue-10',
          to: accountScopedRoute('security_settings_index'),
        },
        ...(isOnChatwootCloud.value
          ? [
              {
                name: 'Settings Billing',
                label: t('SIDEBAR.BILLING'),
                icon: 'i-lucide-credit-card',
                iconColor: 'text-n-teal-10',
                to: accountScopedRoute('billing_settings_index'),
              },
            ]
          : []),
      ],
    },
  ];
});
</script>

<template>
  <aside
    v-on-click-outside="[
      closeMobileSidebar,
      {
        ignore: [
          '#mobile-sidebar-launcher',
          '[data-popover-content]',
          '[data-popover-backdrop]',
        ],
      },
    ]"
    class="dark bg-n-solid-3 flex flex-col text-sm pb-px fixed top-0 ltr:left-0 rtl:right-0 h-full z-40 w-[200px] md:w-auto md:relative md:flex-shrink-0 md:ltr:translate-x-0 md:rtl:translate-x-0 ltr:shadow-[6px_0_24px_-12px_rgba(11,31,58,0.45)] rtl:shadow-[-6px_0_24px_-12px_rgba(11,31,58,0.45)]"
    :class="[
      sidebarColorClasses,
      {
        'shadow-lg': isMobileSidebarOpen,
        'ltr:-translate-x-full rtl:translate-x-full': !isMobileSidebarOpen,
        'transition-transform duration-200 ease-out md:transition-[width]':
          !isResizing,
      },
    ]"
    :style="isMobile ? undefined : { width: `${sidebarWidth}px` }"
  >
    <section class="relative z-50 flex flex-col flex-shrink-0">
      <div
        class="flex items-center min-w-0 h-[72px]"
        :class="isEffectivelyCollapsed ? 'justify-center px-1' : 'gap-2.5 px-5'"
      >
        <span
          class="grid flex-shrink-0 p-[3px] overflow-hidden bg-white rounded-lg size-8 place-items-center shadow-[0_0_0_1px_rgba(255,255,255,0.12),0_4px_10px_-4px_rgba(0,0,0,0.45)]"
        >
          <Logo class="object-contain size-full" />
        </span>
        <span
          v-if="!isEffectivelyCollapsed"
          class="min-w-0 text-base font-bold text-white truncate"
        >
          {{ globalConfig.brandName || t('SIDEBAR_ITEMS.BRAND_NAME') }}
        </span>
      </div>
    </section>
    <nav
      class="grid overflow-y-scroll flex-grow gap-2 pb-5 no-scrollbar min-w-0"
      :class="isEffectivelyCollapsed ? 'px-1' : 'px-3'"
    >
      <ul
        class="flex flex-col gap-0.5 m-0 list-none min-w-0"
        :class="{ 'items-center': isEffectivelyCollapsed }"
      >
        <SidebarGroup
          v-for="item in menuItems"
          :key="item.name"
          v-bind="item"
        />
      </ul>
    </nav>
    <section class="relative z-50 flex-shrink-0">
      <div
        class="pointer-events-none absolute inset-x-0 -top-8 h-8 bg-gradient-to-t from-n-background to-transparent"
      />
      <div
        class="flex"
        :class="
          isEffectivelyCollapsed ? 'justify-center px-1 py-2' : 'px-3 pt-3'
        "
      >
        <SidebarProfileMenu
          :is-collapsed="isEffectivelyCollapsed"
          @open-key-shortcut-modal="emit('openKeyShortcutModal')"
          @show-create-account-modal="emit('showCreateAccountModal')"
        />
      </div>
      <div
        class="flex items-center gap-2 px-4 pt-2.5 pb-3"
        :class="isEffectivelyCollapsed ? 'justify-center' : 'justify-between'"
        :title="isEffectivelyCollapsed ? availabilityLabel : undefined"
      >
        <span class="flex items-center min-w-0 gap-2">
          <span
            class="flex-shrink-0 rounded-full size-2"
            :class="availabilityColor"
          />
          <span
            v-if="!isEffectivelyCollapsed"
            class="text-xs font-semibold truncate text-n-slate-12"
          >
            {{ availabilityLabel }}
          </span>
        </span>
        <span
          v-if="!isEffectivelyCollapsed && globalConfig.appVersion"
          class="flex-shrink-0 font-mono text-[11px] text-n-slate-10"
        >
          {{ `v${globalConfig.appVersion}` }}
        </span>
      </div>
    </section>
    <Button
      v-tooltip.right="
        isEffectivelyCollapsed ? $t('SIDEBAR.EXPAND') : $t('SIDEBAR.COLLAPSE')
      "
      :icon="
        isEffectivelyCollapsed
          ? 'i-lucide-chevron-right'
          : 'i-lucide-chevron-left'
      "
      slate
      xs
      class="hidden md:inline-flex absolute top-11 z-50 rounded-full border shadow-sm ltr:-right-3 rtl:-left-3 rtl:rotate-180 bg-n-solid-2 border-n-weak hover:bg-n-alpha-2"
      @click="onResizeHandleDoubleClick"
    />
    <!-- Resize Handle (desktop only) -->
    <div
      class="hidden md:block absolute top-0 h-full w-1 cursor-col-resize z-40 ltr:right-0 rtl:left-0 group"
      @mousedown="onResizeStart"
      @touchstart="onResizeStart"
      @dblclick="onResizeHandleDoubleClick"
    >
      <div
        class="absolute top-0 h-full w-px ltr:right-0 rtl:left-0 bg-transparent group-hover:bg-n-brand transition-colors"
        :class="{ 'bg-n-brand': isResizing }"
      />
    </div>
  </aside>
</template>
