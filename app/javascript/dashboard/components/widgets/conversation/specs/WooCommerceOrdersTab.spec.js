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

  it('shows product details without an expand toggle', async () => {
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
                billing: {
                  first_name: 'Ada',
                  last_name: 'Lovelace',
                  email: 'customer@example.com',
                },
                shipping: {
                  first_name: 'Ada',
                  last_name: 'Lovelace',
                  city: 'Tel Aviv',
                },
                shipping_lines: [
                  { method_title: 'Home delivery', total: '29.00' },
                ],
                line_items: [
                  {
                    name: 'Product name',
                    quantity: 1,
                    total: '199.00',
                    sku: 'SKU-1',
                    image_url:
                      'https://buyshop.co.il/wp-content/uploads/product.jpg',
                  },
                ],
              },
            ],
          },
        ],
      },
    });

    const wrapper = mountTab();
    await flushPromises();

    expect(
      wrapper.find('[data-testid="woocommerce-order-toggle"]').exists()
    ).toBe(false);
    expect(wrapper.text()).toContain('Ada Lovelace');
    expect(wrapper.text()).toContain('Product name');
    expect(wrapper.text()).toContain('Home delivery');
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
});
