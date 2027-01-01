import { flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import DataExportsAPI from 'dashboard/api/dataExports';
import Drawer from '../ConversationExportDrawer.vue';
import ReportExport from '../ReportExport.vue';

const { push } = vi.hoisted(() => ({ push: vi.fn() }));
vi.mock('vue-router', async original => ({
  ...(await original()),
  useRouter: () => ({ push }),
}));
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(9),
    accountScopedRoute: (name, params, query) => ({
      name,
      params: { accountId: 9, ...params },
      query,
    }),
  }),
}));
vi.mock('dashboard/composables/useConfig', () => ({
  useConfig: () => ({ isEnterprise: true }),
}));
vi.mock('dashboard/api/dataExports', () => ({
  default: { preview: vi.fn(), create: vi.fn(), get: vi.fn() },
}));
const activity = { payload: [], capacity: { limit: 2, in_use: 0 } };
const selection = {
  data_type: 'conversations',
  filters: { inbox_ids: [7] },
  columns: ['conversation_display_id'],
  include_message_history: true,
};

function mountFlow(dispatch = vi.fn()) {
  return mount(ReportExport, {
    props: { initialFilters: selection.filters },
    global: {
      stubs: { ConversationExportDrawer: true },
      config: {
        globalProperties: {
          $store: {
            dispatch,
            getters: {
              'accounts/isFeatureEnabledonAccount': (_, flag) => flag === 'sla',
              'inboxes/getInboxes': [{ id: 7, name: 'Support' }],
              'teams/getTeams': [],
              'labels/getLabels': [],
              'agents/getAgents': [],
            },
          },
        },
      },
    },
  });
}
describe('report export connections', () => {
  it('loads active exports, previews with the selected filters and opens the saved entry', async () => {
    DataExportsAPI.get.mockResolvedValue({ data: activity });
    DataExportsAPI.preview.mockResolvedValue({ data: { rows: [] } });
    DataExportsAPI.create.mockResolvedValue({ data: { id: 14 } });
    const wrapper = mountFlow();
    await flushPromises();
    const drawer = wrapper.getComponent(Drawer);
    expect(drawer.props('initialFilters')).toEqual({ inbox_ids: [7] });
    expect(drawer.props('options').team_ids[0].id).toBe('none');
    expect(drawer.props('availableColumns')).toContain('sla_status');
    expect(drawer.props('availableColumns')).not.toContain(
      'last_captain_handoff_at'
    );
    expect(drawer.props('activity')).toEqual(activity);
    expect(DataExportsAPI.get).toHaveBeenCalledWith({
      status: 'active',
      signal: expect.anything(),
    });
    await drawer.props('preview')(selection, undefined);
    expect(DataExportsAPI.preview).toHaveBeenCalledWith(selection, undefined);
    expect(DataExportsAPI.create).not.toHaveBeenCalled();
    drawer.vm.$emit('submit', selection);
    await flushPromises();
    expect(DataExportsAPI.create).toHaveBeenCalledWith(selection);
    expect(push).toHaveBeenCalledWith(
      expect.objectContaining({
        name: 'settings_data_export_show',
        params: { accountId: 9, dataExportId: 14 },
      })
    );
    wrapper.unmount();
  });

  it.each([
    ['inboxes/get', false],
    ['labels/get', false],
    ['agents/get', false],
    ['teams/get', new Error('Unavailable')],
  ])('retries filter loading when %s fails', async (action, failure) => {
    const dispatch = vi.fn(async name => {
      if (name !== action) return undefined;
      if (failure instanceof Error) throw failure;
      return failure;
    });
    DataExportsAPI.get.mockResolvedValue({ data: activity });
    const wrapper = mountFlow(dispatch);
    const drawer = wrapper.getComponent(Drawer);
    await flushPromises();
    expect(drawer.props('choicesError')).toBe(true);
    expect(drawer.props('activityError')).toBe(false);

    dispatch.mockResolvedValue(true);
    drawer.vm.$emit('retryChoices');
    await flushPromises();
    expect(
      dispatch.mock.calls.filter(([name]) => name === action)
    ).toHaveLength(2);
    expect(drawer.props('choicesError')).toBe(false);
    expect(DataExportsAPI.get).toHaveBeenCalledTimes(1);
    wrapper.unmount();
  });

  it('explains a rejected export if capacity already recovered', async () => {
    DataExportsAPI.get.mockResolvedValue({ data: activity });
    DataExportsAPI.create.mockRejectedValueOnce({
      response: {
        status: 409,
        data: { ...activity, code: 'export_limit_reached' },
      },
    });
    const wrapper = mountFlow();
    await flushPromises();
    const drawer = wrapper.getComponent(Drawer);
    drawer.vm.$emit('submit', selection);
    await flushPromises();
    expect(drawer.props('activity').capacity.in_use).toBe(0);
    expect(drawer.props('error')).toBe('DATA_EXPORTS.SLOT_AVAILABLE');
    wrapper.unmount();
  });

  it('uses conflict capacity immediately and clears it after a slot opens', async () => {
    const full = {
      code: 'export_limit_reached',
      payload: [],
      capacity: { limit: 2, in_use: 2 },
    };
    DataExportsAPI.get
      .mockResolvedValueOnce({ data: activity })
      .mockResolvedValueOnce({ data: activity });
    DataExportsAPI.create.mockRejectedValueOnce({
      response: { status: 409, data: full },
    });
    const wrapper = mountFlow();
    await flushPromises();
    const drawer = wrapper.getComponent(Drawer);
    drawer.vm.$emit('submit', selection);
    await flushPromises();
    expect(drawer.props('activity')).toEqual(full);
    drawer.vm.$emit('refresh');
    await flushPromises();
    expect(drawer.props('activity')).toEqual(activity);
    expect(drawer.props('error')).toBe('');
    wrapper.unmount();
  });
});
