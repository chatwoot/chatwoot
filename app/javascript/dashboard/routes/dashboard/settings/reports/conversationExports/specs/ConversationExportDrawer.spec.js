import { flushPromises, mount } from '@vue/test-utils';
import Drawer from '../ConversationExportDrawer.vue';
import { createI18n } from 'vue-i18n';
import reportMessages from 'dashboard/i18n/locale/en/report.json';
import {
  dateSelection,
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
    ExportFilterChoices: true,
  },
  mocks: { $t: key => key },
};
function mountDrawer(preview) {
  return mount(Drawer, {
    global,
    props: {
      initialFilters: {},
      options: {},
      availableColumns: columns.base,
      historyRoute: {},
      entryRoute: () => ({}),
      activity: { capacity: { limit: 2, in_use: 0 }, payload: [] },
      preview,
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
    expect(wrapper.find('tbody').text()).toBe('24');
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
    const dates = {
      created_at: dateSelection(inherited.created_at),
      resolved_at: dateSelection(),
      last_activity_at: dateSelection(),
    };
    expect(exportFilters(dates, { inbox_ids: [{ id: 12 }] })).toEqual(
      inherited
    );
    dates.created_at = { mode: 'after', start: '2026-11-01' };
    expect(exportFilters(dates, {})).toEqual({
      created_at: { gte: end.toISOString() },
    });
    dates.created_at = { mode: 'between', start: '2026-11-01', end: '' };
    expect(exportFilters(dates, {})).toBeNull();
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
      exportFilters(
        {
          created_at: dateSelection(bounds),
          last_activity_at: dateSelection(),
          resolved_at: dateSelection(),
        },
        {}
      ).created_at
    ).toEqual(bounds);
  }
);
