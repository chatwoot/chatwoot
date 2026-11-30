import { flushPromises, shallowMount } from '@vue/test-utils';
import { ref } from 'vue';
import ImapSmtpOption from '../ImapSmtpOption.vue';
import Input from 'dashboard/components-next/input/Input.vue';

const dispatch = vi.fn().mockResolvedValue({ id: 1 });

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('vue-router', () => ({ useRouter: () => ({ replace: vi.fn() }) }));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch }),
  useMapGetter: () => ref({}),
}));

describe('ImapSmtpOption', () => {
  it('creates a manual inbox without starting import before the agent step', async () => {
    const wrapper = shallowMount(ImapSmtpOption);
    const inputs = wrapper.findAllComponents(Input);
    const field = suffix =>
      inputs.find(input => input.props('label').endsWith(suffix));
    await field('CHANNEL_NAME.LABEL').setValue('Support');
    await field('EMAIL.LABEL').setValue('support@example.com');
    await field('IMAP.ADDRESS.LABEL').setValue('imap.example.com');
    await field('IMAP.PASSWORD.LABEL').setValue('password');
    await wrapper.get('form').trigger('submit');
    await flushPromises();

    expect(dispatch).toHaveBeenCalledWith('inboxes/createChannel', {
      name: 'Support',
      defer_imap_fetch: true,
      channel: expect.objectContaining({
        imap_enabled: true,
        smtp_enabled: false,
      }),
    });
  });

  it('keeps the default login in sync while typing but preserves a custom login', async () => {
    const wrapper = shallowMount(ImapSmtpOption);
    const inputs = wrapper.findAllComponents(Input);
    const email = inputs.find(input =>
      input.props('label').endsWith('EMAIL.LABEL')
    );
    const login = inputs.find(input =>
      input.props('label').endsWith('IMAP.LOGIN.LABEL')
    );

    await email.setValue('s');
    await email.setValue('support@example.com');
    expect(login.props('modelValue')).toBe('support@example.com');

    await login.setValue('custom-login');
    await email.setValue('help@example.com');
    expect(login.props('modelValue')).toBe('custom-login');
  });
});
