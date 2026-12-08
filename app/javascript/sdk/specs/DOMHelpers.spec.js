import { restoreWidgetInDOM } from '../DOMHelpers';

describe('#restoreWidgetInDOM', () => {
  let widgetHolder;
  let newBody;

  beforeEach(() => {
    widgetHolder = document.createElement('div');
    widgetHolder.id = 'cw-widget-holder';
    document.body.appendChild(widgetHolder);
    newBody = document.createElement('body');
    window.$chatwoot = { hasLoaded: true };
  });

  afterEach(() => {
    widgetHolder.remove();
    delete window.$chatwoot;
  });

  it('marks the widget as not loaded when it moves the frame to the new body', () => {
    restoreWidgetInDOM(newBody);

    expect(newBody.querySelector('#cw-widget-holder')).toBe(widgetHolder);
    expect(window.$chatwoot.hasLoaded).toBe(false);
  });

  it('keeps the widget loaded when the new body already has the frame', () => {
    const newHolder = document.createElement('div');
    newHolder.id = 'cw-widget-holder';
    newBody.appendChild(newHolder);

    restoreWidgetInDOM(newBody);

    expect(window.$chatwoot.hasLoaded).toBe(true);
  });
});
