import { mount } from '@vue/test-utils';
import WooCommerceOrderItem from '../WooCommerceOrderItem.vue';

const orderPayload = (overrides = {}) => ({
  id: 1,
  number: '1',
  status: 'processing',
  created_at: '2026-12-01T10:00:00Z',
  total: '10.00',
  currency: 'ILS',
  admin_url:
    'https://buyshop.co.il/wp-admin/admin.php?page=wc-orders&action=edit&id=1',
  billing: {
    first_name: 'Ada',
    last_name: 'Lovelace',
    company: 'Analytical Engines',
    email: 'customer@example.com',
    phone: '+972552611696',
    address_1: '1 Rothschild',
    address_2: '',
    city: 'Tel Aviv',
    state: '',
    postcode: '6688101',
    country: 'IL',
  },
  shipping: {
    first_name: 'Ada',
    last_name: 'Lovelace',
    company: '',
    address_1: '1 Rothschild',
    address_2: '',
    city: 'Tel Aviv',
    state: '',
    postcode: '6688101',
    country: 'IL',
  },
  shipping_lines: [{ method_title: 'Home delivery', total: '29.00' }],
  line_items: [
    {
      name: 'Product name',
      quantity: 1,
      total: '199.00',
      sku: 'SKU-1',
      image_url: 'https://buyshop.co.il/wp-content/uploads/product.jpg',
    },
  ],
  ...overrides,
});

const mountItem = (props = {}) =>
  mount(WooCommerceOrderItem, {
    props: { order: orderPayload(), detailed: true, ...props },
    global: {
      mocks: {
        $t: (key, values) =>
          values ? `${key}:${JSON.stringify(values)}` : key,
      },
    },
  });

describe('WooCommerceOrderItem', () => {
  afterEach(() => {
    vi.restoreAllMocks();
  });

  it('treats an unzoned GMT created_at as UTC', () => {
    const OriginalDate = Date;
    const parsed = [];

    vi.spyOn(global, 'Date').mockImplementation(function mockedDate(...args) {
      if (args.length === 1 && typeof args[0] === 'string') {
        parsed.push(args[0]);
      }
      if (new.target) {
        return new OriginalDate(...args);
      }
      return OriginalDate(...args);
    });

    mount(WooCommerceOrderItem, {
      props: { order: orderPayload({ created_at: '2026-12-01T10:00:00' }) },
      global: { mocks: { $t: key => key } },
    });

    expect(parsed).toContain('2026-12-01T10:00:00Z');
    expect(parsed).not.toContain('2026-12-01T10:00:00');
  });

  it('shows buyer, shipping, and product cards when detailed', () => {
    const wrapper = mountItem();

    expect(
      wrapper.find('[data-testid="woocommerce-order-toggle"]').exists()
    ).toBe(false);
    expect(
      wrapper.get('[data-testid="woocommerce-order-buyer"]').text()
    ).toContain('Ada Lovelace');
    expect(
      wrapper.get('[data-testid="woocommerce-order-buyer"]').text()
    ).toContain('customer@example.com');
    expect(
      wrapper.get('[data-testid="woocommerce-order-shipping"]').text()
    ).toContain('Home delivery');
    expect(
      wrapper.get('[data-testid="woocommerce-order-product"]').text()
    ).toContain('Product name');
    expect(
      wrapper.get('[data-testid="woocommerce-order-product"]').text()
    ).toContain('SKU-1');
    expect(
      wrapper
        .get('[data-testid="woocommerce-order-product-image"]')
        .attributes('src')
    ).toBe('https://buyshop.co.il/wp-content/uploads/product.jpg');
  });

  it('hides the compact sidebar extras', () => {
    const wrapper = mountItem({ detailed: false });

    expect(
      wrapper.find('[data-testid="woocommerce-order-buyer"]').exists()
    ).toBe(false);
    expect(
      wrapper.find('[data-testid="woocommerce-order-shipping"]').exists()
    ).toBe(false);
    expect(
      wrapper.find('[data-testid="woocommerce-order-product"]').exists()
    ).toBe(false);
  });

  it('hides missing image, SKU, and shipping while keeping the rest of the order', async () => {
    const wrapper = mountItem({
      order: orderPayload({
        shipping: {
          first_name: '',
          last_name: '',
          company: '',
          address_1: '',
          address_2: '',
          city: '',
          state: '',
          postcode: '',
          country: '',
        },
        shipping_lines: [],
        line_items: [
          {
            name: 'Product name',
            quantity: 2,
            total: '20.00',
            sku: '',
            image_url: '',
          },
        ],
      }),
    });

    expect(
      wrapper.find('[data-testid="woocommerce-order-shipping"]').exists()
    ).toBe(false);
    expect(
      wrapper.find('[data-testid="woocommerce-order-product-image"]').exists()
    ).toBe(false);
    expect(
      wrapper.get('[data-testid="woocommerce-order-product"]').text()
    ).toContain('Product name');
    expect(
      wrapper.get('[data-testid="woocommerce-order-product"]').text()
    ).not.toContain('SKU-1');
  });

  it('still shows buyer and shipping when the order has no line items', () => {
    const wrapper = mountItem({
      order: orderPayload({ line_items: [] }),
    });

    expect(
      wrapper.get('[data-testid="woocommerce-order-buyer"]').text()
    ).toContain('Ada Lovelace');
    expect(
      wrapper.get('[data-testid="woocommerce-order-shipping"]').text()
    ).toContain('Home delivery');
    expect(
      wrapper.find('[data-testid="woocommerce-order-products"]').exists()
    ).toBe(false);
  });

  it('hides a broken product image without hiding the product card', async () => {
    const wrapper = mountItem();

    await wrapper
      .get('[data-testid="woocommerce-order-product-image"]')
      .trigger('error');

    expect(
      wrapper.find('[data-testid="woocommerce-order-product-image"]').exists()
    ).toBe(false);
    expect(
      wrapper.get('[data-testid="woocommerce-order-product"]').text()
    ).toContain('Product name');
  });
});
