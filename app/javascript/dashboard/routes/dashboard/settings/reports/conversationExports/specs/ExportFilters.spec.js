import { flushPromises, mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import { ref } from 'vue';
import report from 'dashboard/i18n/locale/en/report.json';
import advancedFilters from 'dashboard/i18n/locale/en/advancedFilters.json';
import datePicker from 'dashboard/i18n/locale/en/datePicker.json';
import ExportFilters from '../ExportFilters.vue';
import {
  exportFilters,
  initialFilterDraft,
  presetSelection,
} from '../selection';

// Use the mounted component's Vue runtime for @vueuse/core's toggle in Vitest.
vi.mock('@vueuse/core', async importOriginal => ({
  ...(await importOriginal()),
  useToggle(initial) {
    const value = ref(initial);
    return [
      value,
      (next = !value.value) => {
        value.value = next;
      },
    ];
  },
}));

const options = {
  inbox_ids: [{ id: 12, name: 'Support inbox' }],
  assignee_ids: [{ id: 'none', name: 'Unassigned' }],
  team_ids: [
    { id: 'none', name: 'No team' },
    { id: 7, name: 'Support team' },
    ...Array.from({ length: 9 }, (_, index) => ({
      id: 100 + index,
      name: `Team ${index}`,
    })),
  ],
  statuses: [{ id: 'open', name: 'Open' }],
  label_ids: [{ id: 'none', name: 'Unlabeled' }],
  priorities: [{ id: 'none', name: 'No priority' }],
};
const i18n = createI18n({
  legacy: false,
  locale: 'en',
  missingWarn: false,
  messages: { en: { ...report, ...advancedFilters, ...datePicker } },
});
const showFilters = (initial = {}, source = options) => {
  const wrapper = mount(ExportFilters, {
    attachTo: document.body,
    global: { plugins: [i18n] },
    props: {
      options: source,
      modelValue: initialFilterDraft(initial, source),
      'onUpdate:modelValue': modelValue => wrapper.setProps({ modelValue }),
    },
  });
  return wrapper;
};
const button = (wrapper, text) =>
  wrapper.findAll('button').find(item => item.text() === text);

it('shows inherited filters, resolves labels when choices arrive, and offers only unused fields', async () => {
  const initial = { inbox_ids: [12], team_ids: ['none'] };
  const wrapper = showFilters(initial, { ...options, inbox_ids: [] });
  expect(wrapper.get('[aria-label="Inbox"]').text()).toContain('12');
  await wrapper.setProps({ options });
  expect(
    wrapper.get('[aria-label="Inbox"] [title="Support inbox"]').text()
  ).toBe('Support inbox');
  expect(wrapper.get('[aria-label="Team"]').text()).toContain('No team');
  const add = button(wrapper, 'Add filter');
  await add.trigger('click');
  expect(
    wrapper.findAll('.n-dropdown-item button').map(item => item.text())
  ).toEqual([
    'Conversation created at',
    'Assignee',
    'Status',
    'Labels',
    'Priority',
  ]);
  await button(wrapper, 'Assignee').trigger('keydown', { key: 'Escape' });
  expect(wrapper.find('.n-dropdown-item').exists()).toBe(false);
  expect(document.activeElement).toBe(add.element);
  expect(add.attributes('aria-expanded')).toBe('false');
  expect(exportFilters(wrapper.props('modelValue'))).toEqual(initial);
  wrapper.unmount();
});

it('searches and selects multiple values, preserves the empty team sentinel, and clears the row', async () => {
  const wrapper = showFilters();
  await button(wrapper, 'Add filter').trigger('click');
  await button(wrapper, 'Team').trigger('click');
  await flushPromises();
  const row = wrapper.get('[aria-label="Team"]');
  const trigger = row.get('button');
  expect(document.activeElement).toBe(trigger.element);
  expect(exportFilters(wrapper.props('modelValue'))).toBeNull();
  await trigger.trigger('click');
  const search = row.get('input');
  await search.setValue('support');
  const beforeSelection = wrapper.props('modelValue');
  await button(row, 'Support team').trigger('click');
  expect(beforeSelection.team_ids).toEqual([]);
  expect(wrapper.emitted('update:modelValue').at(-1)[0].team_ids).toEqual([
    { id: 7, name: 'Support team' },
  ]);
  expect(row.get('button[aria-pressed="true"]').text()).toBe('Support team');
  await search.setValue('no team');
  await button(row, 'No team').trigger('click');
  expect(exportFilters(wrapper.props('modelValue'))).toEqual({
    team_ids: [7, 'none'],
  });
  await search.trigger('keydown', { key: 'Escape' });
  await row.get('button[aria-label="Remove Team filter"]').trigger('click');
  expect(wrapper.find('[aria-label="Team"]').exists()).toBe(false);
  expect(exportFilters(wrapper.props('modelValue'))).toEqual({});
  expect(document.activeElement).toBe(button(wrapper, 'Add filter').element);
  wrapper.unmount();
});

it('edits inherited date bounds, blocks incomplete ranges, and can clear every condition', async () => {
  const start = new Date(2026, 10, 1);
  const end = new Date(2026, 10, 3);
  const initial = {
    created_at: { gte: start.toISOString(), lt: end.toISOString() },
    statuses: ['open'],
  };
  const wrapper = showFilters(initial);
  const row = wrapper.get('[aria-label="Conversation created at"]');
  expect(row.get('input[aria-label="Filter date"]').element.value).toBe(
    '2026-11-01'
  );
  const lastDate = row.get('input[aria-label="End date"]');
  expect(lastDate.element.value).toBe('2026-11-02');
  expect(exportFilters(wrapper.props('modelValue'))).toEqual(initial);
  const previousRange = wrapper.props('modelValue').created_at;
  await lastDate.setValue('2026-10-30');
  expect(previousRange.end).toBe('2026-11-02');
  expect(wrapper.emitted('update:modelValue').at(-1)[0].created_at.end).toBe(
    '2026-10-30'
  );
  expect(exportFilters(wrapper.props('modelValue'))).toBeNull();
  await button(row, 'Between').trigger('click');
  await button(row, 'Before').trigger('click');
  expect(row.findAll('input[type="date"]')).toHaveLength(1);
  expect(document.activeElement).toBe(button(row, 'Before').element);
  expect(exportFilters(wrapper.props('modelValue')).created_at).toEqual({
    lt: start.toISOString(),
  });
  await button(wrapper, 'Clear filters').trigger('click');
  expect(wrapper.findAll('[data-filter]')).toHaveLength(0);
  expect(exportFilters(wrapper.props('modelValue'))).toEqual({});
  wrapper.unmount();
});

it('starts a new date filter on the last 7 days, fills other presets in one pick, and turns into a custom range when a date is edited', async () => {
  const wrapper = showFilters();
  await button(wrapper, 'Add filter').trigger('click');
  await button(wrapper, 'Conversation created at').trigger('click');
  await flushPromises();
  const row = wrapper.get('[aria-label="Conversation created at"]');
  const today = row.get('input[aria-label="End date"]').element.value;
  expect(row.get('button').text()).toBe('Last 7 days');
  expect(exportFilters(wrapper.props('modelValue'))).not.toBeNull();
  await row.get('button').trigger('click');
  await button(row, 'Last 30 days').trigger('click');
  expect(wrapper.props('modelValue').created_at).toEqual(
    presetSelection('last30days')
  );
  expect(row.get('input[aria-label="End date"]').element.value).toBe(today);
  await row.get('input[aria-label="Filter date"]').setValue('2026-01-01');
  expect(wrapper.props('modelValue').created_at).toEqual({
    mode: 'between',
    start: '2026-01-01',
    end: today,
  });
  expect(row.get('button').text()).toBe('Between');
  wrapper.unmount();
});
