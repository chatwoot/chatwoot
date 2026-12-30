import { flushPromises, mount } from '@vue/test-utils';
import { useAlert } from 'dashboard/composables';
import DataExportsAPI from 'dashboard/api/dataExports';
import Dialog from '../NewExportDialog.vue';

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/api/dataExports', () => ({ default: { create: vi.fn() } }));
vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, values) => (values?.count ? `${key}: ${values.count}` : key),
  }),
}));

const mountDialog = () =>
  mount(Dialog, {
    props: { show: true, selection: { label: 'vip' } },
    global: {
      stubs: {
        Dialog: {
          emits: ['confirm'],
          methods: { open() {}, close() {} },
          template: '<button @click="$emit(\'confirm\')"/>',
        },
      },
      mocks: { $t: key => key },
    },
  });

it('does not take a user back to a contact export after they leave and reopen the dialog', async () => {
  let complete;
  DataExportsAPI.create.mockReturnValueOnce(
    new Promise(resolve => {
      complete = resolve;
    })
  );
  const wrapper = mountDialog();
  await wrapper.get('button').trigger('click');
  await wrapper.setProps({ show: false });
  await wrapper.setProps({ show: true, selection: { label: 'other' } });
  complete({ data: { id: 5 } });
  await flushPromises();
  expect(wrapper.emitted('created')).toBeUndefined();
  wrapper.unmount();
});

it('explains a capacity conflict on the existing contact export path', async () => {
  DataExportsAPI.create.mockRejectedValueOnce({
    response: {
      status: 409,
      data: { code: 'export_limit_reached', capacity: { limit: 2, in_use: 2 } },
    },
  });
  const wrapper = mountDialog();
  await wrapper.get('button').trigger('click');
  await flushPromises();
  expect(useAlert).toHaveBeenCalledWith('CONVERSATION_EXPORT.LIMIT: 2');
  expect(wrapper.emitted('created')).toBeUndefined();
  wrapper.unmount();
});
