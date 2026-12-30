import actionQueryGenerator from '../actionQueryGenerator';

const testData = [
  {
    action_name: 'add_label',
    action_params: [{ id: 'testlabel', name: 'testlabel' }],
  },
  {
    action_name: 'assign_team',
    action_params: [
      {
        id: 1,
        name: 'sales team',
        description: 'This is our internal sales team',
        allow_auto_assign: true,
        account_id: 1,
        is_member: true,
      },
    ],
  },
];

const finalResult = [
  {
    action_name: 'add_label',
    action_params: ['testlabel'],
  },
  {
    action_name: 'assign_team',
    action_params: [1],
  },
];

describe('#actionQueryGenerator', () => {
  it('returns the correct format of filter query', () => {
    expect(actionQueryGenerator(testData)).toEqual(finalResult);
    expect(
      actionQueryGenerator(testData).every(i => Array.isArray(i.action_params))
    ).toBe(true);
  });

  it('normalizes null, undefined, and empty string action_params to an empty array', () => {
    const actions = [
      { action_name: 'assign_team', action_params: null },
      { action_name: 'assign_agent', action_params: undefined },
      { action_name: 'send_message', action_params: '' },
    ];

    expect(actionQueryGenerator(actions)).toEqual([
      { action_name: 'assign_team', action_params: [] },
      { action_name: 'assign_agent', action_params: [] },
      { action_name: 'send_message', action_params: [] },
    ]);
  });

  it('extracts id from a single object action_params and wraps non-id objects and primitives', () => {
    const actions = [
      { action_name: 'assign_team', action_params: { id: 4, name: 'Support' } },
      {
        action_name: 'send_email_to_team',
        action_params: { team_ids: [1], message: 'Hi' },
      },
      { action_name: 'send_message', action_params: 'Hello' },
    ];

    expect(actionQueryGenerator(actions)).toEqual([
      { action_name: 'assign_team', action_params: [4] },
      {
        action_name: 'send_email_to_team',
        action_params: [{ team_ids: [1], message: 'Hi' }],
      },
      { action_name: 'send_message', action_params: ['Hello'] },
    ]);
  });
});
