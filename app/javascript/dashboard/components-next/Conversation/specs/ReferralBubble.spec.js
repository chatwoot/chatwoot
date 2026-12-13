import { mount } from '@vue/test-utils';
import ReferralBubble from '../ReferralBubble.vue';

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));

const referral = {
  source_url: 'https://fb.me/sample-ad',
  source_type: 'ad',
  headline: 'Special offer',
  body: 'Limited time only.',
  media_type: 'image',
  image_url: 'https://example.com/ad.jpg',
};

const mountComponent = (props = {}) =>
  mount(ReferralBubble, {
    props: { referral: { ...referral, ...props } },
  });

describe('ReferralBubble', () => {
  it.each(['http://example.com/ad', 'https://example.com/ad'])(
    'links the media and call to action for %s',
    sourceUrl => {
      const wrapper = mountComponent({ source_url: sourceUrl });
      const links = wrapper.findAll('a');

      expect(links).toHaveLength(2);
      links.forEach(link => {
        expect(link.attributes('href')).toBe(sourceUrl);
        expect(link.attributes('target')).toBe('_blank');
        expect(link.attributes('rel')).toBe('noopener noreferrer');
      });
    }
  );

  /* eslint-disable no-script-url */
  it.each([
    'javascript:',
    ' \nJaVaScRiPt:',
    'data:text/plain,referral',
    '//example.com/ad',
    'not a url',
  ])('does not link an unsafe referral URL: %s', sourceUrl => {
    const wrapper = mountComponent({ source_url: sourceUrl });

    expect(wrapper.findAll('a[href]')).toHaveLength(0);
    expect(wrapper.get('img').attributes('src')).toBe(referral.image_url);
    expect(wrapper.text()).toContain(referral.headline);
    expect(wrapper.text()).toContain(referral.body);
  });
  /* eslint-enable no-script-url */
});
