import { shallowMount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import Settings from '../Settings.vue';

withFullI18n('fa');

const inbox = {
  id: 42,
  name: 'Bandwidth SMS',
  channel_type: 'Channel::Sms',
  medium: 'sms',
  provider: 'bandwidth',
  bandwidth_oauth_enabled: false,
  provider_config: { account_id: 'ACC', application_id: 'APP' },
  selected_feature_flags: [],
  greeting_enabled: false,
  enable_email_collect: false,
  allow_messages_after_resolved: true,
  continuity_via_email: true,
  lock_to_single_conversation: false,
  sender_name_type: 'friendly',
};

const store = createStore({
  getters: {
    getCurrentAccountId: () => 1,
    'accounts/isFeatureEnabledonAccount': () => () => false,
    'globalConfig/isOnChatwootCloud': () => false,
    'globalConfig/isMetaMessageSendingDisabled': () => false,
    'inboxes/getUIFlags': () => ({}),
    'portals/allPortals': () => [],
    'inboxes/getInbox': () => () => inbox,
    'inboxes/getInstagramInboxByInstagramId': () => () => null,
  },
});

describe('Bandwidth legacy notice in Persian settings', () => {
  it('shows the migration deadline in the legacy reconnection banner', () => {
    const dispatch = vi.spyOn(store, 'dispatch').mockResolvedValue();
    const wrapper = shallowMount(Settings, {
      global: {
        plugins: [store],
        mocks: {
          $route: {
            name: 'settings_inbox_show',
            params: { accountId: '1', inboxId: String(inbox.id) },
            query: {},
          },
          $router: { replace: vi.fn(), push: vi.fn() },
        },
        stubs: {
          InboxReconnectionRequired: {
            props: ['description'],
            template: '<div class="legacy-banner">{{ description }}</div>',
          },
        },
      },
    });

    expect(wrapper.find('.legacy-banner').text()).toBe(
      'برای حفظ اتصال این صندوق ورودی، اعتبارنامه‌های Bandwidth خود را پیش از ۲ دسامبر ۲۰۲۶ به‌روزرسانی کنید.'
    );
    expect(wrapper.text()).not.toContain(
      'این صندوق ورودی از OAuth استفاده می‌کند.'
    );

    dispatch.mockRestore();
  });
});
