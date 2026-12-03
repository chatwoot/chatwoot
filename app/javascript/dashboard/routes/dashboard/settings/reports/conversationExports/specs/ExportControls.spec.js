import { mount } from '@vue/test-utils';
import ExportColumns from '../ExportColumns.vue';

const translate = (key, values = {}) =>
  `${key} ${Object.values(values).join(' ')}`.trim();

it('pins the ID and lets you find, select, reorder and remove optional columns', async () => {
  const wrapper = mount(ExportColumns, {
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
  const checkbox = label =>
    wrapper
      .findAll('label')
      .find(item => item.text() === label)
      .get('input');
  expect(checkbox('Conversation display ID').element.checked).toBe(true);
  expect(checkbox('Conversation display ID').element.disabled).toBe(true);
  const search = wrapper.get('input[type="search"]');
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
