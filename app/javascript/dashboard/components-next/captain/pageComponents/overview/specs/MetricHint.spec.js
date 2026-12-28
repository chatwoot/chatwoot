import { flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import MetricHint from '../MetricHint.vue';

vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ref(false),
}));

const REST_DELAY = 160;
const NOTE_LABEL = 'CAPTAIN.OVERVIEW.HINT_DETAILS_LABEL';

describe('MetricHint', () => {
  let wrapper;

  const mountHint = (props = {}) => {
    wrapper = mount(MetricHint, {
      props: {
        label: 'Reopen rate',
        description: 'Share of resolutions that reopened.',
        ...props,
      },
      global: { stubs: { teleport: true }, mocks: { $t: key => key } },
      attachTo: document.body,
    });
  };

  const trigger = () => wrapper.find('button[aria-label="Reopen rate"]');
  const popover = () => wrapper.find('[data-popover-content]');
  const note = () => wrapper.find('[data-metric-note]');
  const isNoteOpen = () => note().attributes('inert') === undefined;

  const pointer = async (element, type, { x = 0, y = 0 } = {}) => {
    const event = new Event(type);
    event.pointerType = 'mouse';
    event.clientX = x;
    event.clientY = y;
    element.dispatchEvent(event);
    await flushPromises();
  };

  const hover = () => pointer(trigger().element.parentElement, 'pointerenter');

  beforeEach(() => {
    vi.useFakeTimers();
  });

  afterEach(() => {
    vi.useRealTimers();
    wrapper?.unmount();
    document.body.innerHTML = '';
  });

  it('shows the description and the note label, with the note closed, on hover', async () => {
    mountHint({ note: 'Lower is better.' });
    await hover();

    expect(popover().text()).toContain('Share of resolutions that reopened.');
    expect(popover().text()).toContain(NOTE_LABEL);
    expect(isNoteOpen()).toBe(false);
  });

  it('opens the note once the pointer rests on the card', async () => {
    mountHint({ note: 'Lower is better.' });
    await hover();
    await pointer(popover().element, 'pointerenter', { x: 10, y: 10 });

    vi.advanceTimersByTime(REST_DELAY);
    await flushPromises();
    expect(isNoteOpen()).toBe(true);
  });

  it('keeps the note closed while the pointer keeps moving across the card', async () => {
    mountHint({ note: 'Lower is better.' });
    await hover();
    await pointer(popover().element, 'pointerenter');

    vi.advanceTimersByTime(REST_DELAY - 10);
    await pointer(popover().element, 'pointermove', { x: 20 });
    vi.advanceTimersByTime(REST_DELAY - 10);
    await flushPromises();
    expect(isNoteOpen()).toBe(false);
  });

  it('opens the note when the trigger is clicked', async () => {
    mountHint({ note: 'Lower is better.' });
    await trigger().trigger('click');

    expect(note().text()).toBe('Lower is better.');
    expect(isNoteOpen()).toBe(true);
  });

  it('opens the note when the card is clicked', async () => {
    mountHint({ note: 'Lower is better.' });
    await hover();
    await popover().find('.text-start').trigger('click');

    expect(isNoteOpen()).toBe(true);
  });

  it('shows no note label or note when there is no note', async () => {
    mountHint();
    await hover();

    expect(popover().text()).toContain('Share of resolutions that reopened.');
    expect(popover().text()).not.toContain(NOTE_LABEL);
    expect(note().exists()).toBe(false);
  });
});
