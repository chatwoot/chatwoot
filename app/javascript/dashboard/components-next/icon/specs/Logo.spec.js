import { mount } from '@vue/test-utils';
import { ref } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';
import Logo from '../Logo.vue';

vi.mock('dashboard/composables/store', () => ({
  useMapGetter: vi.fn(),
}));

describe('dashboard logo', () => {
  it('displays the Anura logo for the default installation', () => {
    useMapGetter.mockReturnValue(
      ref({
        installationName: 'Chatwoot',
        logoThumbnail: '/brand-assets/logo_thumbnail.svg',
      })
    );

    expect(mount(Logo).get('img').attributes('src')).toBe(
      '/brand-assets/anura-logo-thumbnail.svg'
    );
  });

  it('displays a configured custom logo', () => {
    useMapGetter.mockReturnValue(
      ref({ installationName: 'Acme', logoThumbnail: '/acme.svg' })
    );

    expect(mount(Logo).get('img').attributes('src')).toBe('/acme.svg');
  });
});
