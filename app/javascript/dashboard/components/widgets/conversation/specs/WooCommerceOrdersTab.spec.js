import { mount, flushPromises } from '@vue/test-utils';
import WooCommerceOrdersTab from '../WooCommerceOrdersTab.vue';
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

const mountTab = (props = {}) =>
  mount(WooCommerceOrdersTab, {
    props: { contactId: 5, ...props },
    global: { mocks: { $t: key => key } },
  });

describe('WooCommerceOrdersTab', () => {
  beforeEach(() => {
    contactState.value = {
      email: 'customer@example.com',
      phone_number: '+972552611696',
    };
    WooCommerceAPI.getOrders.mockReset();
  });

  it('expands line items for the full order history', async () => {
    WooCommerceAPI.getOrders.mockResolvedValue({
      data: {
        stores: [
          {
            id: 12,
            name: 'BuyShop',
            error: null,
            orders: [
              {
                id: 1234,
                number: '1234',
                status: 'processing',
                created_at: '2026-12-01T10:00:00Z',
                total: '199.00',
                currency: 'ILS',
                admin_url:
                  'https://buyshop.co.il/wp-admin/admin.php?page=wc-orders&action=edit&id=1234',
                line_items: [
                  { name: 'Product name', quantity: 1, total: '199.00' },
                ],
              },
            ],
          },
        ],
      },
    });

    const wrapper = mountTab();
    await flushPromises();
    await wrapper
      .get('[data-testid="woocommerce-order-toggle"]')
      .trigger('click');

    expect(wrapper.text()).toContain('Product name');
  });

  it('renders the full order list instead of the compact five-order cap', async () => {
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

    const wrapper = mountTab();
    await flushPromises();

    expect(wrapper.findAll('[data-testid="woocommerce-order"]')).toHaveLength(
      6
    );
  });

  it('hides line items until the order is expanded', async () => {
    WooCommerceAPI.getOrders.mockResolvedValue({
      data: {
        stores: [
          {
            id: 12,
            name: 'BuyShop',
            error: null,
            orders: [
              {
                id: 1234,
                number: '1234',
                status: 'processing',
                created_at: '2026-12-01T10:00:00Z',
                total: '199.00',
                currency: 'ILS',
                admin_url:
                  'https://buyshop.co.il/wp-admin/admin.php?page=wc-orders&action=edit&id=1234',
                line_items: [
                  { name: 'Product name', quantity: 1, total: '199.00' },
                ],
              },
            ],
          },
        ],
      },
    });

    const wrapper = mountTab();
    await flushPromises();

    expect(wrapper.text()).not.toContain('Product name');
  });
});
