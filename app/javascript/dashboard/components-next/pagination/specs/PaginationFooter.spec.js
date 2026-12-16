import { mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import PaginationFooter from '../PaginationFooter.vue';

const messages = {
  en: {
    PAGINATION_FOOTER: {
      SHOWING: 'Showing {startItem} - {endItem} of {totalItems} items',
      CURRENT_PAGE_INFO: 'of {totalPages} pages',
      FIRST_PAGE: 'First page',
      PREVIOUS_PAGE: 'Previous page',
      NEXT_PAGE: 'Next page',
      LAST_PAGE: 'Last page',
    },
  },
};

describe('PaginationFooter', () => {
  it('assigns accessible names to all pagination buttons', () => {
    const i18n = createI18n({
      legacy: false,
      locale: 'en',
      messages,
    });

    const wrapper = mount(PaginationFooter, {
      props: {
        currentPage: 2,
        totalItems: 50,
        itemsPerPage: 10,
      },
      global: {
        plugins: [i18n],
      },
    });

    const labels = wrapper
      .findAll('button')
      .map(button => button.attributes('aria-label'));

    expect(labels).toEqual([
      'First page',
      'Previous page',
      'Next page',
      'Last page',
    ]);
  });
});
