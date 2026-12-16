import { mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import { nextTick } from 'vue';
import integrations from 'dashboard/i18n/locale/en/integrations.json';
import StripeRefundLimitsDialog from '../StripeRefundLimitsDialog.vue';
import ComboBox from 'dashboard/components-next/combobox/ComboBox.vue';

describe('StripeRefundLimitsDialog', () => {
  let wrapper;
  const limits = {
    max_amounts: { usd: 5000, jpy: 500 },
    max_payment_age_days: 30,
    max_refunds: 2,
    refund_period_days: 14,
  };

  beforeEach(async () => {
    wrapper = mount(StripeRefundLimitsDialog, {
      global: {
        plugins: [
          createI18n({
            legacy: false,
            locale: 'en',
            messages: { en: integrations },
            missingWarn: false,
          }),
        ],
        stubs: {
          Dialog: {
            name: 'Dialog',
            template: '<div><slot /></div>',
            methods: { open() {}, close() {} },
          },
        },
      },
    });
    wrapper.vm.open(limits);
    await nextTick();
  });

  afterEach(() => wrapper.unmount());

  it('previews the two independent periods and saves exact minor units', async () => {
    expect(wrapper.text()).toContain('50 USD, 500 JPY');
    expect(wrapper.text()).toContain('within 30 days');
    expect(wrapper.text()).toContain('2 refunds in any 14 days');
    await wrapper.get('input[type="number"]').setValue('17.25');
    expect(wrapper.text()).toContain('17.25 USD');
    wrapper.getComponent({ name: 'Dialog' }).vm.$emit('confirm');
    expect(wrapper.emitted('save')[0][0]).toEqual({
      ...limits,
      max_amounts: { usd: 1725, jpy: 500 },
    });
  });

  it('waits for input on a new currency and clears cancelled drafts', async () => {
    await wrapper
      .findAll('button')
      .find(button => button.text().includes('Add currency'))
      .trigger('click');
    expect(wrapper.findAllComponents(ComboBox)).toHaveLength(3);
    expect(wrapper.find('[role="alert"]').exists()).toBe(false);
    expect(wrapper.find('[aria-live]').exists()).toBe(false);
    wrapper.vm.open(null, true);
    await nextTick();
    expect(wrapper.findAllComponents(ComboBox)).toHaveLength(1);
    expect(wrapper.get('input[type="number"]').element.value).toBe('');
  });

  it('excludes other selected currencies and prevents rounding a refund cap', async () => {
    const picker = wrapper.findAllComponents(ComboBox)[0];
    const choices = picker.props('options').map(option => option.value);
    expect(choices).toContain('USD');
    expect(choices).not.toContain('JPY');
    await wrapper.findAll('input[type="number"]')[1].setValue('500.5');
    expect(wrapper.find('[aria-live]').exists()).toBe(false);
    wrapper.getComponent({ name: 'Dialog' }).vm.$emit('confirm');
    expect(wrapper.get('[role="alert"]').text()).toContain('JPY');
    expect(wrapper.emitted('save')).toBeUndefined();
  });
});
