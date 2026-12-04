import { mount } from '@vue/test-utils';
import ExportColumns from '../ExportColumns.vue';

const translate = (key, values = {}) =>
  `${key} ${Object.values(values).join(' ')}`.trim();

const openColumns = async () => {
  const wrapper = mount(ExportColumns, {
    attachTo: document.body,
    props: {
      modelValue: ['created_at', 'status'],
      requiredLabel: 'Conversation display ID',
      options: [
        { value: 'created_at', label: 'Created at' },
        { value: 'status', label: 'Status' },
        { value: 'labels', label: 'Labels' },
      ],
      'onUpdate:modelValue': columns =>
        wrapper.setProps({ modelValue: columns }),
    },
    global: { mocks: { $t: translate } },
  });
  await wrapper.get('button[aria-expanded="false"]').trigger('click');
  return wrapper;
};

it('pins the ID and lets you find, select, reorder and remove optional columns', async () => {
  const wrapper = await openColumns();
  const checkbox = label =>
    wrapper
      .findAll('label')
      .find(item => item.text() === label)
      .get('input');
  expect(checkbox('Conversation display ID').element.checked).toBe(true);
  expect(checkbox('Conversation display ID').element.disabled).toBe(true);
  const search = wrapper.get(
    'input[aria-label="CONVERSATION_EXPORT.SEARCH_COLUMNS"]'
  );
  await search.setValue('  LAB  ');
  expect(wrapper.findAll('label').map(item => item.text())).toEqual(['Labels']);
  await checkbox('Labels').setValue(true);
  await search.setValue('');
  expect(
    wrapper.get('button[aria-label="DATA_EXPORTS.MOVE_UP Created at"]').element
      .disabled
  ).toBe(true);
  expect(
    wrapper.get('button[aria-label="DATA_EXPORTS.MOVE_DOWN Labels"]').element
      .disabled
  ).toBe(true);
  expect(wrapper.props('modelValue')).toEqual([
    'created_at',
    'status',
    'labels',
  ]);
  await wrapper
    .get('button[aria-label="DATA_EXPORTS.MOVE_UP Labels"]')
    .trigger('click');
  expect(wrapper.props('modelValue')).toEqual([
    'created_at',
    'labels',
    'status',
  ]);
  await checkbox('Created at').setValue(false);
  expect(wrapper.props('modelValue')).toEqual(['labels', 'status']);
  await search.setValue('absent');
  expect(wrapper.get('[role="status"]').text()).toBe(
    'CONVERSATION_EXPORT.NO_MATCHING_COLUMNS'
  );
  expect(wrapper.findAll('input[type="checkbox"]')).toHaveLength(0);
  wrapper.unmount();
});

it('moves a column to the row it is dragged over', async () => {
  const wrapper = await openColumns();
  const row = label =>
    wrapper.findAll('li[draggable="true"]').find(item => item.text() === label);
  await row('Status').trigger('dragstart');
  await row('Created at').trigger('dragover');
  expect(wrapper.props('modelValue')).toEqual(['status', 'created_at']);
  wrapper.unmount();
});

it('closes on Escape without passing the key on to the side panel', async () => {
  const wrapper = await openColumns();
  const onWindowKeydown = vi.fn();
  window.addEventListener('keydown', onWindowKeydown);
  await wrapper
    .get('input[aria-label="CONVERSATION_EXPORT.SEARCH_COLUMNS"]')
    .trigger('keydown', { key: 'Escape' });
  window.removeEventListener('keydown', onWindowKeydown);
  const trigger = wrapper.get('button[aria-expanded="false"]');
  expect(onWindowKeydown).not.toHaveBeenCalled();
  expect(wrapper.find('li').exists()).toBe(false);
  expect(document.activeElement).toBe(trigger.element);
  wrapper.unmount();
});
