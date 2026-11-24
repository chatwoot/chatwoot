import { shallowMount } from '@vue/test-utils';
import { describe, expect, it, vi } from 'vitest';
import OtherAttribute from '../OtherAttribute.vue';

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));

const mountAttribute = (value, attributeDisplayType = 'link') =>
  shallowMount(OtherAttribute, {
    props: {
      attribute: { attributeKey: 'homepage', attributeDisplayType, value },
      isEditingView: true,
    },
    global: { directives: { onClickaway: {} } },
  });

describe('OtherAttribute', () => {
  it('renders an http or https link value as an anchor', () => {
    const wrapper = mountAttribute('https://www.chatwoot.com');

    const anchor = wrapper.get('a');
    expect(anchor.attributes('href')).toBe('https://www.chatwoot.com');
    expect(anchor.text()).toBe('https://www.chatwoot.com');
  });

  it.each([
    // eslint-disable-next-line no-script-url
    'javascript:alert(1)//',
    'data:text/html,hello',
    'vbscript:msgbox(1)',
    'www.chatwoot.com',
  ])('renders %s as plain text without an anchor', value => {
    const wrapper = mountAttribute(value);

    expect(wrapper.find('a').exists()).toBe(false);
    expect(wrapper.text()).toContain(value);
  });

  it('does not render an anchor for non-link attributes', () => {
    const wrapper = mountAttribute('https://www.chatwoot.com', 'text');

    expect(wrapper.find('a').exists()).toBe(false);
  });
});
