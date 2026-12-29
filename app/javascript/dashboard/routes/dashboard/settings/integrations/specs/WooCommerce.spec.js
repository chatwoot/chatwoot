import { mount, flushPromises } from '@vue/test-utils';
import WooCommerce from '../WooCommerce.vue';
import WooCommerceAPI from 'dashboard/api/integrations/woocommerce';

vi.mock('dashboard/api/integrations/woocommerce', () => ({
  default: {
    getStores: vi.fn(),
    createStore: vi.fn(),
    updateStore: vi.fn(),
    deleteStore: vi.fn(),
  },
}));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key }),
}));

vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ({ value: { id: 1 } }),
  useStore: () => ({ dispatch: vi.fn() }),
}));

const store = {
  id: 12,
  name: 'BuyShop',
  store_url: 'https://buyshop.co.il',
  consumer_key: 'ck_key',
};

const global = {
  mocks: { $t: key => key },
  stubs: {
    SettingsLayout: {
      template: '<div><slot name="header" /><slot name="body" /></div>',
    },
    BaseSettingsHeader: true,
    Input: {
      props: ['modelValue', 'label', 'type', 'message'],
      emits: ['update:modelValue'],
      template:
        '<label>{{ label }}<input :value="modelValue" :type="type" @input="$emit(\'update:modelValue\', $event.target.value)" /></label>',
    },
    Button: {
      props: ['label', 'disabled', 'isLoading'],
      template:
        '<button type="button" :disabled="disabled">{{ label }}</button>',
    },
  },
};

const buttonByLabel = (wrapper, key) =>
  wrapper.findAll('button').find(button => button.text() === key);

const fillForm = async (wrapper, values) => {
  const inputs = wrapper.findAll('input');
  const fields = ['name', 'store_url', 'consumer_key', 'consumer_secret'];
  await Promise.all(
    fields.map((field, index) =>
      values[field] === undefined
        ? Promise.resolve()
        : inputs.at(index).setValue(values[field])
    )
  );
};

describe('WooCommerce settings', () => {
  beforeEach(() => {
    WooCommerceAPI.getStores.mockResolvedValue({ data: { stores: [store] } });
    WooCommerceAPI.createStore.mockResolvedValue({ data: { store } });
    WooCommerceAPI.updateStore.mockResolvedValue({
      data: { store: { ...store, name: 'BuyShop IL' } },
    });
    WooCommerceAPI.deleteStore.mockResolvedValue({});
  });

  it('renders connected stores', async () => {
    WooCommerceAPI.getStores.mockResolvedValue({
      data: {
        stores: [
          {
            id: 12,
            name: 'BuyShop',
            store_url: 'https://buyshop.co.il',
            consumer_key: 'ck_key',
          },
        ],
      },
    });

    const wrapper = mount(WooCommerce, { global });
    await flushPromises();

    expect(wrapper.text()).toContain('BuyShop');
    expect(wrapper.text()).toContain('https://buyshop.co.il');
  });

  it('adds a store', async () => {
    WooCommerceAPI.getStores
      .mockResolvedValueOnce({ data: { stores: [] } })
      .mockResolvedValueOnce({ data: { stores: [store] } });

    const wrapper = mount(WooCommerce, { global });
    await flushPromises();

    await fillForm(wrapper, {
      name: 'BuyShop',
      store_url: 'https://buyshop.co.il',
      consumer_key: 'ck_key',
      consumer_secret: 'cs_secret',
    });
    await wrapper.get('form').trigger('submit');
    await flushPromises();

    expect(WooCommerceAPI.createStore).toHaveBeenCalledWith({
      name: 'BuyShop',
      store_url: 'https://buyshop.co.il',
      consumer_key: 'ck_key',
      consumer_secret: 'cs_secret',
    });
    expect(wrapper.text()).toContain('BuyShop');
  });

  it('updates a store and keeps a blank consumer secret', async () => {
    const wrapper = mount(WooCommerce, { global });
    await flushPromises();

    await buttonByLabel(
      wrapper,
      'INTEGRATION_SETTINGS.WOOCOMMERCE.EDIT'
    ).trigger('click');
    await fillForm(wrapper, { name: 'BuyShop IL' });
    await wrapper.get('form').trigger('submit');
    await flushPromises();

    expect(WooCommerceAPI.updateStore).toHaveBeenCalledWith(12, {
      name: 'BuyShop IL',
      store_url: 'https://buyshop.co.il',
      consumer_key: 'ck_key',
      consumer_secret: '',
    });
  });

  it('disconnects a store', async () => {
    WooCommerceAPI.getStores
      .mockResolvedValueOnce({ data: { stores: [store] } })
      .mockResolvedValueOnce({ data: { stores: [] } });

    const wrapper = mount(WooCommerce, { global });
    await flushPromises();

    await buttonByLabel(
      wrapper,
      'INTEGRATION_SETTINGS.WOOCOMMERCE.DISCONNECT'
    ).trigger('click');
    await flushPromises();

    expect(WooCommerceAPI.deleteStore).toHaveBeenCalledWith(12);
    expect(wrapper.text()).not.toContain('BuyShop');
  });

  it('shows API error text', async () => {
    WooCommerceAPI.getStores.mockResolvedValue({ data: { stores: [] } });
    WooCommerceAPI.createStore.mockRejectedValue({
      response: { data: { error: '401 Unauthorized' } },
    });

    const wrapper = mount(WooCommerce, { global });
    await flushPromises();

    await fillForm(wrapper, {
      name: 'BuyShop',
      store_url: 'https://buyshop.co.il',
      consumer_key: 'ck_key',
      consumer_secret: 'cs_secret',
    });
    await wrapper.get('form').trigger('submit');
    await flushPromises();

    expect(wrapper.text()).toContain('401 Unauthorized');
  });

  it('never displays a stored consumer secret', async () => {
    const wrapper = mount(WooCommerce, { global });
    await flushPromises();

    expect(wrapper.text()).not.toContain('cs_secret');
    expect(wrapper.find('input[type="password"]').element.value).toBe('');

    await buttonByLabel(
      wrapper,
      'INTEGRATION_SETTINGS.WOOCOMMERCE.EDIT'
    ).trigger('click');

    expect(wrapper.find('input[type="password"]').element.value).toBe('');
    expect(wrapper.text()).not.toContain('cs_secret');
  });
});
