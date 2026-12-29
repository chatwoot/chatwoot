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
  line_items: [],
  ...overrides,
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
});
