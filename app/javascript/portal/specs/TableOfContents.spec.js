import { shallowMount } from '@vue/test-utils';
import TableOfContents from '../components/TableOfContents.vue';

describe('TableOfContents', () => {
  beforeEach(() => {
    vi.stubGlobal(
      'IntersectionObserver',
      class {
        observe = vi.fn();

        disconnect = vi.fn();
      }
    );
  });

  afterEach(() => vi.unstubAllGlobals());

  it('keeps the phone number of an RTL heading in order', () => {
    const wrapper = shallowMount(TableOfContents, {
      props: {
        rows: [{ slug: 'phone', tag: 'h2', title: '021 8877 6655 تلفن' }],
      },
    });
    const title = wrapper.find('a > span');

    expect(title.attributes('dir')).toBe('rtl');
    expect(title.text()).toBe('\u2066\u202d021 8877 6655\u202c\u2069 تلفن');
  });
});
