import { mount } from '@vue/test-utils';
import { reactive } from 'vue';
import Pagination from '../Pagination.vue';

const ButtonStub = {
  name: 'Button',
  props: ['icon', 'disabled', 'color', 'xs', 'outline', 'ghost', 'slate'],
  emits: ['click'],
  template:
    '<button type="button" :disabled="disabled" @click="$emit(\'click\')"><slot /></button>',
};

describe('table Pagination', () => {
  const createTable = () =>
    reactive({
      pageIndex: 0,
      pageSize: 10,
      setPageIndex: vi.fn(function setPageIndex(index) {
        this.pageIndex = index;
      }),
      setPageSize: vi.fn(),
      getState() {
        return {
          pagination: { pageIndex: this.pageIndex, pageSize: this.pageSize },
        };
      },
      getPageCount: () => 5,
      getRowCount: () => 45,
      getCanPreviousPage: () => false,
      getCanNextPage: () => true,
      previousPage: vi.fn(),
      nextPage: vi.fn(),
    });

  const mountPagination = table =>
    mount(Pagination, {
      props: { table },
      global: {
        mocks: {
          $t: (key, params) =>
            params
              ? `${key}:${params.start}-${params.end}/${params.total}`
              : key,
        },
        stubs: { Button: ButtonStub, FilterSelect: true },
      },
    });

  beforeEach(() => {
    document.documentElement.lang = 'fa';
  });

  afterEach(() => {
    document.documentElement.lang = 'en';
  });

  it('renders Persian page labels while keeping numeric page values', async () => {
    const table = createTable();
    const wrapper = mountPagination(table);
    const pageButtons = wrapper
      .findAll('nav button')
      .filter(button => button.text());

    expect(pageButtons.map(button => button.text())).toEqual(['۱', '۲', '۳']);

    await pageButtons[1].trigger('click');
    expect(table.setPageIndex).toHaveBeenCalledWith(1);
    expect(table.pageIndex).toBe(1);
    expect(pageButtons[1].get('span').classes()).toContain('text-n-brand');
    expect(pageButtons[0].get('span').classes()).not.toContain('text-n-brand');
    wrapper.unmount();
  });
});
