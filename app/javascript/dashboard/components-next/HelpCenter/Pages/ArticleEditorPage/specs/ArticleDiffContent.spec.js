import { mount } from '@vue/test-utils';
import VueDOMPurifyHTML from 'vue-dompurify-html';
import ArticleDiffContent from '../ArticleDiffContent.vue';

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));

const mountDiff = props =>
  mount(ArticleDiffContent, { props, global: { plugins: [VueDOMPurifyHTML] } });

describe('ArticleDiffContent', () => {
  it('keeps a block that is only a phone number in order in an RTL article', () => {
    const wrapper = mountDiff({
      fromContent: 'سلام\n\n021 8877 6655',
      toContent: 'سلام\n\n021 4433 2211',
    });

    const numbers = wrapper.findAll('bdo').map(number => number.text());
    expect(numbers).toEqual(['021 8877 6655', '021 4433 2211']);
  });

  it('leaves the numbers of an LTR article alone', () => {
    const wrapper = mountDiff({
      fromContent: 'Hello\n\n021 8877 6655',
      toContent: 'Hello\n\n021 4433 2211',
    });

    expect(wrapper.find('bdo').exists()).toBe(false);
  });

  it('keeps the phone number of an RTL title in order', () => {
    const wrapper = mountDiff({
      fromTitle: 'تلفن 021 8877 6655',
      toTitle: 'تلفن 021 8877 6655 دفتر',
    });

    expect(wrapper.find('h1').text()).toBe(
      'تلفن \u2066\u202d021 8877 6655\u202c\u2069 دفتر'
    );
  });
});
