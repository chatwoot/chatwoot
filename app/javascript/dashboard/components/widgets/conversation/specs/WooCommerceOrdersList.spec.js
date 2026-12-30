import { mount, flushPromises } from '@vue/test-utils';
import WooCommerceOrdersList from '../WooCommerceOrdersList.vue';
import WooCommerceAPI from 'dashboard/api/integrations/woocommerce';

const contactState = vi.hoisted(() => ({
  value: {
    email: 'customer@example.com',
    phone_number: '+972552611696',
  },
}));

vi.mock('dashboard/api/integrations/woocommerce', () => ({
  default: { getOrders: vi.fn() },
}));

vi.mock('dashboard/composables/store', () => ({
  useFunctionGetter: () => contactState,
}));

const searchableContact = {
  email: 'customer@example.com',
  phone_number: '+972552611696',
};

const orderPayload = (overrides = {}) => ({
  id: 1,
  number: '1',
  status: 'processing',
  created_at: '2026-12-01T10:00:00Z',
  total: '10.00',
  currency: 'ILS',
  admin_url:
    'https://buyshop.co.il/wp-admin/admin.php?page=wc-orders&action=edit&id=1',
  line_items: [],
  ...overrides,
});

const mountList = (props = {}) =>
  mount(WooCommerceOrdersList, {
    props: { contactId: 5, ...props },
    global: { mocks: { $t: key => key } },
  });

describe('WooCommerceOrdersList', () => {
  beforeEach(() => {
    contactState.value = { ...searchableContact };
    WooCommerceAPI.getOrders.mockReset();
  });

  it('groups compact orders by store and shows at most five per store', async () => {
    WooCommerceAPI.getOrders.mockResolvedValue({
      data: {
        stores: [
          {
            id: 12,
            name: 'BuyShop',
            error: null,
            orders: Array.from({ length: 6 }, (_, index) => ({
              id: index + 1,
              number: String(index + 1),
              status: 'processing',
              created_at: '2026-12-01T10:00:00Z',
              total: '10.00',
              currency: 'ILS',
              admin_url:
                'https://buyshop.co.il/wp-admin/admin.php?page=wc-orders&action=edit&id=1',
              line_items: [],
            })),
          },
        ],
      },
    });

    const wrapper = mountList();
    await flushPromises();

    expect(wrapper.text()).toContain('BuyShop');
    expect(wrapper.findAll('[data-testid="woocommerce-order"]')).toHaveLength(
      5
    );
  });

  it('asks the agent to add an email or phone and does not fetch orders', async () => {
    contactState.value = { email: '', phone_number: '' };

    const wrapper = mountList();
    await flushPromises();

    expect(WooCommerceAPI.getOrders).not.toHaveBeenCalled();
    expect(wrapper.text()).toContain(
      'CONVERSATION_SIDEBAR.WOOCOMMERCE.MISSING_CONTACT'
    );
  });

  it('shows a loading state while orders are fetched', () => {
    WooCommerceAPI.getOrders.mockReturnValue(new Promise(() => {}));

    const wrapper = mountList();

    expect(wrapper.find('.animate-spin').exists()).toBe(true);
  });

  it('shows an empty state when a store has no matching orders', async () => {
    WooCommerceAPI.getOrders.mockResolvedValue({
      data: {
        stores: [
          {
            id: 12,
            name: 'BuyShop',
            error: null,
            orders: [],
          },
        ],
      },
    });

    const wrapper = mountList();
    await flushPromises();

    expect(wrapper.text()).toContain('BuyShop');
    expect(wrapper.text()).toContain(
      'CONVERSATION_SIDEBAR.WOOCOMMERCE.NO_ORDERS'
    );
  });

  it('shows a per-store error without hiding other stores', async () => {
    WooCommerceAPI.getOrders.mockResolvedValue({
      data: {
        stores: [
          {
            id: 12,
            name: 'BuyShop',
            error: 'Store timeout',
            orders: [],
          },
          {
            id: 13,
            name: 'Other Shop',
            error: null,
            orders: [orderPayload({ id: 99, number: '99' })],
          },
        ],
      },
    });

    const wrapper = mountList();
    await flushPromises();

    expect(wrapper.text()).toContain('BuyShop');
    expect(wrapper.text()).toContain('Store timeout');
    expect(wrapper.text()).toContain('Other Shop');
    expect(wrapper.findAll('[data-testid="woocommerce-order"]')).toHaveLength(
      1
    );
  });

  it('ignores a slower previous-contact response after switching conversations', async () => {
    const previousRequest = Promise.withResolvers();
    WooCommerceAPI.getOrders.mockImplementation((contactId, signal) => {
      if (contactId === 5) {
        if (signal) {
          signal.addEventListener('abort', () => {
            const error = new Error('canceled');
            error.name = 'CanceledError';
            error.code = 'ERR_CANCELED';
            previousRequest.reject(error);
          });
        }
        return previousRequest.promise;
      }

      return Promise.resolve({
        data: {
          stores: [
            {
              id: 13,
              name: 'Current Store',
              error: null,
              orders: [orderPayload({ id: 2, number: '2' })],
            },
          ],
        },
      });
    });

    const wrapper = mountList({ contactId: 5 });
    await wrapper.setProps({ contactId: 6 });
    await flushPromises();

    expect(WooCommerceAPI.getOrders).toHaveBeenCalledWith(
      6,
      expect.any(AbortSignal)
    );
    expect(wrapper.text()).toContain('Current Store');
    expect(wrapper.text()).not.toContain('Previous Store');

    previousRequest.resolve({
      data: {
        stores: [
          {
            id: 12,
            name: 'Previous Store',
            error: null,
            orders: [orderPayload({ id: 1, number: '1' })],
          },
        ],
      },
    });
    await flushPromises();

    expect(wrapper.text()).toContain('Current Store');
    expect(wrapper.text()).not.toContain('Previous Store');
  });

  it('keeps the compact sidebar free of buyer, shipping, and product cards', async () => {
    WooCommerceAPI.getOrders.mockResolvedValue({
      data: {
        stores: [
          {
            id: 12,
            name: 'BuyShop',
            error: null,
            orders: [
              orderPayload({
                billing: { first_name: 'Ada', last_name: 'Lovelace' },
                shipping: { city: 'Tel Aviv' },
                shipping_lines: [
                  { method_title: 'Home delivery', total: '29.00' },
                ],
                line_items: [
                  { name: 'Product name', quantity: 1, total: '10.00' },
                ],
              }),
            ],
          },
        ],
      },
    });

    const wrapper = mountList();
    await flushPromises();

    expect(
      wrapper.find('[data-testid="woocommerce-order-buyer"]').exists()
    ).toBe(false);
    expect(wrapper.text()).not.toContain('Ada Lovelace');
    expect(wrapper.text()).not.toContain('Product name');
  });

  it('links the order number to the WooCommerce admin URL', async () => {
    WooCommerceAPI.getOrders.mockResolvedValue({
      data: {
        stores: [
          {
            id: 12,
            name: 'BuyShop',
            error: null,
            orders: [orderPayload()],
          },
        ],
      },
    });

    const wrapper = mountList();
    await flushPromises();

    const link = wrapper.get('[data-testid="woocommerce-order"] a');
    expect(link.attributes('href')).toBe(
      'https://buyshop.co.il/wp-admin/admin.php?page=wc-orders&action=edit&id=1'
    );
    expect(link.attributes('target')).toBe('_blank');
    expect(link.attributes('rel')).toBe('noopener noreferrer');
  });
});
