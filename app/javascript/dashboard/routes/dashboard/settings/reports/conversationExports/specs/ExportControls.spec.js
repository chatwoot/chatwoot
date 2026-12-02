import { mount } from '@vue/test-utils';
import ExportColumns from '../ExportColumns.vue';
import ExportFilterChoices from '../ExportFilterChoices.vue';

const translate = (key, values = {}) =>
  `${key} ${Object.values(values).join(' ')}`.trim();

it('adds, reorders and removes a column with labelled native controls', async () => {
  const wrapper = mount(ExportColumns, {
    props: {
      modelValue: ['created_at', 'status'],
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
  await wrapper.get('select').setValue('labels');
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
  await wrapper
    .get('button[aria-label="DATA_EXPORTS.REMOVE_COLUMN Created at"]')
    .trigger('click');
  expect(wrapper.props('modelValue')).toEqual(['labels', 'status']);
  wrapper.unmount();
});

it('filters and selects choices without losing their API ids', async () => {
  const wrapper = mount(ExportFilterChoices, {
    props: {
      label: 'Teams',
      options: [
        { id: 'none', name: 'No team' },
        { id: 7, name: 'Support' },
      ],
      modelValue: [],
      'onUpdate:modelValue': choices =>
        wrapper.setProps({ modelValue: choices }),
    },
    global: { mocks: { $t: translate } },
  });
  const details = wrapper.get('details');
  details.element.open = true;
  await details.trigger('toggle');
  const search = wrapper.get('input[type="search"]');
  await search.setValue('support');
  const box = wrapper.get('input[type="checkbox"]');
  expect(box.element.labels[0].textContent).toContain('Support');
  await box.setValue(true);
  await search.setValue('no team');
  await wrapper.get('input[type="checkbox"]').setValue(true);
  expect(wrapper.props('modelValue').map(choice => choice.id)).toEqual([
    7,
    'none',
  ]);
  wrapper.unmount();
});
