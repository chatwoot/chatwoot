import { mount } from '@vue/test-utils';
import VueDOMPurifyHTML from 'vue-dompurify-html';
import { domPurifyConfig } from 'shared/helpers/HTMLSanitizer';

import BillingHelpCard from '../components/BillingHelpCard.vue';

const CONTENT =
  '**Jane Doe** is your point of contact. [Schedule a meeting](https://cal.com/jane/30min).';

const mountComponent = () =>
  mount(BillingHelpCard, {
    props: { content: CONTENT },
    global: {
      plugins: [[VueDOMPurifyHTML, domPurifyConfig]],
      mocks: {
        $t: key => (key === 'BILLING_SETTINGS.HELP.TITLE' ? 'Help title' : key),
      },
    },
  });

describe('BillingHelpCard', () => {
  it('shows the title and renders the markdown content', () => {
    const wrapper = mountComponent();

    expect(wrapper.find('h3').text()).toBe('Help title');
    expect(wrapper.find('strong').text()).toBe('Jane Doe');
  });

  it('opens links in a new tab', () => {
    const wrapper = mountComponent();
    const link = wrapper.find('a');

    expect(link.attributes('href')).toBe('https://cal.com/jane/30min');
    expect(link.attributes('target')).toBe('_blank');
  });
});
