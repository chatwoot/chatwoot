import { frontendURL } from 'dashboard/helper/URLHelper.js';

import CampaignsPageRouteView from './pages/CampaignsPageRouteView.vue';
import LiveChatCampaignsPage from './pages/LiveChatCampaignsPage.vue';
import SMSCampaignsPage from './pages/SMSCampaignsPage.vue';
import WhatsAppCampaignsPage from './pages/WhatsAppCampaignsPage.vue';
import ZbsCampaignsPage from './pages/ZbsCampaignsPage.vue';
import ZbsReportPage from './pages/ZbsReportPage.vue';
import ZbsTemplateDesignsPage from './pages/ZbsTemplateDesignsPage.vue';
import ZbsTemplateEditorPage from './pages/ZbsTemplateEditorPage.vue';
import WhatsAppCampaignAnalyticsPage from './pages/WhatsAppCampaignAnalyticsPage.vue';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';

const meta = {
  featureFlag: FEATURE_FLAGS.CAMPAIGNS,
  permissions: ['administrator'],
};

const campaignsRoutes = {
  routes: [
    {
      path: frontendURL('accounts/:accountId/campaigns'),
      component: CampaignsPageRouteView,
      children: [
        {
          path: '',
          redirect: to => {
            return { name: 'campaigns_ongoing_index', params: to.params };
          },
        },
        {
          path: 'ongoing',
          name: 'campaigns_ongoing_index',
          meta,
          redirect: to => {
            return { name: 'campaigns_livechat_index', params: to.params };
          },
        },
        {
          path: 'one_off',
          name: 'campaigns_one_off_index',
          meta,
          redirect: to => {
            return { name: 'campaigns_sms_index', params: to.params };
          },
        },
        {
          path: 'live_chat',
          name: 'campaigns_livechat_index',
          meta,
          component: LiveChatCampaignsPage,
        },
        {
          path: 'sms',
          name: 'campaigns_sms_index',
          meta,
          component: SMSCampaignsPage,
        },
        {
          path: 'whatsapp',
          name: 'campaigns_whatsapp_index',
          meta: {
            ...meta,
            featureFlag: FEATURE_FLAGS.WHATSAPP_CAMPAIGNS,
          },
          component: WhatsAppCampaignsPage,
        },
        {
          path: 'zbs',
          name: 'campaigns_zbs_index',
          meta,
          component: ZbsCampaignsPage,
        },
        {
          path: 'zbs/usage',
          name: 'campaigns_zbs_usage',
          meta,
          component: ZbsReportPage,
        },
        {
          path: 'zbs/templates',
          name: 'campaigns_zbs_templates',
          meta,
          component: ZbsTemplateDesignsPage,
        },
        {
          path: 'zbs/templates/:inboxId/new',
          name: 'campaigns_zbs_template_new',
          meta,
          component: ZbsTemplateEditorPage,
        },
        {
          path: 'zbs/templates/:inboxId/:designId',
          name: 'campaigns_zbs_template_edit',
          meta,
          component: ZbsTemplateEditorPage,
        },
        {
          path: 'whatsapp/:campaignId/analytics',
          name: 'campaigns_whatsapp_analytics',
          meta: {
            ...meta,
            featureFlag: FEATURE_FLAGS.WHATSAPP_CAMPAIGNS,
          },
          component: WhatsAppCampaignAnalyticsPage,
        },
      ],
    },
  ],
};

export default campaignsRoutes;
