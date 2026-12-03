import { flushPromises, mount } from '@vue/test-utils';
import Drawer from '../ConversationExportDrawer.vue';
import { createI18n } from 'vue-i18n';
import reportMessages from 'dashboard/i18n/locale/en/report.json';
import {
  dateSelection,
  initialFilterDraft,
  exportFilters,
  reportExportFilters,
} from '../selection';
import columns from '../columns.json';

const i18n = createI18n({
  legacy: false,
  locale: 'fr',
  fallbackLocale: 'en',
  missingWarn: false,
  fallbackWarn: false,
  messages: {
    en: reportMessages,
    fr: { CONVERSATION_EXPORT: { COLUMNS: { status: 'Statut' } } },
  },
});
const global = {
  plugins: [i18n],
  stubs: {
    SidePanel: {
      methods: { open() {}, close() {} },
      template: '<main><slot/><slot name="footer"/></main>',
    },
    Button: { props: ['label'], template: '<button>{{ label }}</button>' },
    RouterLink: { template: '<a><slot/></a>' },
    ExportColumns: true,
  },
  mocks: { $t: key => key },
};
function mountDrawer(preview, props = {}) {
  return mount(Drawer, {
    global,
    props: {
      initialFilters: {},
      options: { team_ids: [] },
      availableColumns: columns.base,
      historyRoute: {},
      entryRoute: () => ({}),
      activity: { capacity: { limit: 2, in_use: 0 }, payload: [] },
      preview,
      ...props,
    },
  });
}

describe('Conversation export drawer', () => {
  it('ignores a stale preview and sends the chosen history and columns only on submit', async () => {
    let finishFirst;
    const preview = vi
      .fn()
      .mockImplementationOnce(
        () =>
          new Promise(resolve => {
            finishFirst = resolve;
          })
      )
      .mockResolvedValue({ rows: [{ conversation_display_id: 24 }] });
    const wrapper = mountDrawer(preview);
    await wrapper.get('input[type="checkbox"]').setValue(true);
    await flushPromises();
    finishFirst({ rows: [{ conversation_display_id: 99 }] });
    await flushPromises();
    expect(wrapper.get('tbody td').text()).toBe('24');
    expect(wrapper.emitted('submit')).toBeUndefined();
    const submit = wrapper.findAll('button').at(-1);
    await submit.trigger('click');
    expect(wrapper.emitted('submit')[0][0]).toEqual({
      data_type: 'conversations',
      filters: {},
      columns: columns.defaults,
      include_message_history: true,
    });
    await wrapper.setProps({
      activity: {
        capacity: { limit: 2, in_use: 2 },
        payload: [
          {
            id: 8,
            name: 'Active export',
            status: 'processing',
            processed_records: 1,
            total_records: 12,
          },
        ],
      },
    });
    expect(submit.attributes('disabled')).toBeDefined();
    expect(wrapper.text()).toContain('Active export');
    await wrapper.setProps({
      activity: { capacity: { limit: 2, in_use: 1 }, payload: [] },
    });
    expect(submit.attributes('disabled')).toBeUndefined();
    wrapper.unmount();
  });

  it('cancels the last preview while a newly added filter is incomplete and reloads after clearing it', async () => {
    let finish;
    const preview = vi
      .fn()
      .mockImplementationOnce(
        () =>
          new Promise(resolve => {
            finish = resolve;
          })
      )
      .mockResolvedValue({ rows: [{ conversation_display_id: 42 }] });
    const wrapper = mountDrawer(preview);
    const filters = wrapper.getComponent({ name: 'ExportFilters' });
    const signal = preview.mock.calls[0][1];
    filters.vm.$emit('update:modelValue', { team_ids: [] });
    await flushPromises();
    expect(signal.aborted).toBe(true);
    finish({ rows: [{ conversation_display_id: 99 }] });
    await flushPromises();
    expect(wrapper.text()).toContain('CONVERSATION_EXPORT.INCOMPLETE_FILTER');
    expect(wrapper.find('tbody').exists()).toBe(false);
    const submit = wrapper.findAll('button').at(-1);
    expect(submit.attributes('disabled')).toBeDefined();
    filters.vm.$emit('update:modelValue', {});
    await flushPromises();
    expect(wrapper.get('tbody td').text()).toBe('42');
    expect(submit.text()).toBe('CONVERSATION_EXPORT.EXPORT_ALL');
    await submit.trigger('click');
    expect(wrapper.emitted('submit')[0][0].filters).toEqual({});
    wrapper.unmount();
  });

  it('updates the rows when an existing filter changes twice before the first response arrives', async () => {
    let finishPrevious;
    const preview = vi
      .fn()
      .mockResolvedValueOnce({ rows: [{ conversation_display_id: 1 }] })
      .mockImplementationOnce(
        () =>
          new Promise(resolve => {
            finishPrevious = resolve;
          })
      )
      .mockResolvedValueOnce({ rows: [{ conversation_display_id: 3 }] });
    const wrapper = mountDrawer(preview, {
      initialFilters: { statuses: ['open'] },
      options: {
        statuses: ['open', 'pending', 'resolved'].map(id => ({ id, name: id })),
      },
    });
    await flushPromises();
    expect(wrapper.get('tbody td').text()).toBe('1');

    const status = wrapper.getComponent({ name: 'MultiSelect' });
    status.vm.$emit('update:modelValue', [{ id: 'pending', name: 'pending' }]);
    await flushPromises();
    expect(preview.mock.lastCall[0].filters).toEqual({ statuses: ['pending'] });
    const pendingRequest = preview.mock.lastCall[1];
    status.vm.$emit('update:modelValue', [
      { id: 'resolved', name: 'resolved' },
    ]);
    await flushPromises();
    expect(pendingRequest.aborted).toBe(true);
    expect(preview.mock.lastCall[0].filters).toEqual({
      statuses: ['resolved'],
    });
    expect(wrapper.get('tbody td').text()).toBe('3');

    finishPrevious({ rows: [{ conversation_display_id: 2 }] });
    await flushPromises();
    expect(wrapper.get('tbody td').text()).toBe('3');
    wrapper.unmount();
  });

  it('renders selected column values, zero durations and missing data distinctly', async () => {
    const preview = vi.fn().mockResolvedValue({
      rows: [
        {
          conversation_display_id: 7,
          first_response_time_seconds: 0,
          labels: ['billing', 'urgent'],
        },
        {
          conversation_display_id: 8,
          first_response_time_seconds: null,
          labels: [],
        },
      ],
    });
    const wrapper = mountDrawer(preview);
    wrapper
      .getComponent({ name: 'ExportColumns' })
      .vm.$emit('update:modelValue', ['first_response_time_seconds', 'labels']);
    await flushPromises();
    expect(preview.mock.lastCall[0].columns).toEqual([
      'conversation_display_id',
      'first_response_time_seconds',
      'labels',
    ]);
    expect(
      wrapper
        .findAll('tbody tr')
        .map(row => row.findAll('td').map(cell => cell.text()))
    ).toEqual([
      ['7', '0', 'billing, urgent'],
      ['8', '—', '—'],
    ]);
    wrapper.unmount();
  });

  it('shows translated column labels with a per-column fallback', async () => {
    const wrapper = mountDrawer(
      vi.fn().mockResolvedValue({ rows: [{ conversation_display_id: 9 }] })
    );
    await flushPromises();
    expect(wrapper.findAll('th').map(header => header.text())).toEqual([
      'Conversation display ID',
      'Created at',
      'Inbox',
      'Assignee',
      'Statut',
    ]);
    wrapper.unmount();
  });

  it('uses the same contact field names in the picker and preview', async () => {
    const wrapper = mountDrawer(
      vi.fn().mockResolvedValue({ rows: [{ conversation_display_id: 9 }] })
    );
    const picker = wrapper.getComponent({ name: 'ExportColumns' });
    const contacts = picker
      .props('options')
      .filter(({ value }) => value.startsWith('contact_'));
    const labels = contacts.map(({ label }) => label);
    expect(labels).toEqual(
      expect.arrayContaining([
        'Contact ID',
        'Contact name',
        'Contact phone',
        'Contact email',
        'Contact country',
      ])
    );
    picker.vm.$emit(
      'update:modelValue',
      contacts.map(({ value }) => value)
    );
    await flushPromises();
    expect(wrapper.findAll('th').map(header => header.text())).toEqual([
      'Conversation display ID',
      ...labels,
    ]);
    wrapper.unmount();
  });

  it('removes a selected Enterprise column if entitlement changes while open', async () => {
    const preview = vi.fn().mockResolvedValue({ rows: [] });
    const wrapper = mountDrawer(preview);
    await wrapper.setProps({
      availableColumns: [...columns.base, 'sla_status'],
    });
    wrapper
      .getComponent({ name: 'ExportColumns' })
      .vm.$emit('update:modelValue', ['sla_status']);
    await flushPromises();
    expect(preview.mock.lastCall[0].columns).toEqual([
      'conversation_display_id',
      'sla_status',
    ]);
    await wrapper.setProps({ availableColumns: columns.base });
    await flushPromises();
    expect(preview.mock.lastCall[0].columns).toEqual([
      'conversation_display_id',
    ]);
    wrapper.unmount();
  });

  it('supports empty and failed previews without requesting a file', async () => {
    const wrapper = mountDrawer(
      vi.fn().mockRejectedValueOnce(new Error()).mockResolvedValue({ rows: [] })
    );
    await flushPromises();
    expect(wrapper.text()).toContain('CONVERSATION_EXPORT.PREVIEW_ERROR');
    await wrapper
      .findAll('button')
      .find(button => button.text() === 'DATA_EXPORTS.RETRY')
      .trigger('click');
    await flushPromises();
    expect(wrapper.text()).toContain('CONVERSATION_EXPORT.EMPTY');
    expect(
      wrapper.findAll('button').at(-1).attributes('disabled')
    ).toBeUndefined();
    wrapper.unmount();
  });
});

describe('conversation export filters', () => {
  it('preserves report dates and supported entity filters and drops chart settings', () => {
    const start = new Date(2026, 10, 1);
    const end = new Date(2026, 10, 2);
    const inherited = reportExportFilters({
      from: +start / 1000,
      to: +end / 1000 - 1,
      groupBy: 'day',
      businessHours: true,
      inboxes: { id: 12 },
    });
    expect(
      exportFilters(initialFilterDraft(inherited, { inbox_ids: [] }))
    ).toEqual(inherited);
    expect(
      exportFilters({ created_at: { mode: 'after', start: '2026-11-01' } })
    ).toEqual({
      created_at: { gte: end.toISOString() },
    });
    expect(
      exportFilters({ created_at: { mode: 'before', start: '2026-11-01' } })
    ).toEqual({
      created_at: { lt: start.toISOString() },
    });
    expect(
      exportFilters({
        created_at: { mode: 'between', start: '2026-11-01', end: '' },
      })
    ).toBeNull();
  });
});

it.each([
  [2026, 2, 8],
  [2026, 10, 1],
])(
  'round trips a complete calendar day across offset changes (%i, %i, %i)',
  (year, month, day) => {
    const start = new Date(year, month, day);
    const exclusiveEnd = new Date(year, month, day + 1);
    const report = {
      from: start.getTime() / 1000,
      to: exclusiveEnd.getTime() / 1000 - 1,
    };
    const bounds = reportExportFilters(report).created_at;
    expect(bounds).toEqual({
      gte: start.toISOString(),
      lt: exclusiveEnd.toISOString(),
    });
    expect(
      exportFilters({ created_at: dateSelection(bounds) }).created_at
    ).toEqual(bounds);
  }
);
