import { restoreWidgetInDOM } from '../DOMHelpers';
import { IFrameHelper } from '../IFrameHelper';

describe('#restoreWidgetInDOM', () => {
  let widgetHolder;
  let newBody;

  beforeEach(() => {
    widgetHolder = document.createElement('div');
    widgetHolder.id = 'cw-widget-holder';
    document.body.appendChild(widgetHolder);
    newBody = document.createElement('body');
    vi.spyOn(IFrameHelper, 'markFrameReloading');
  });

  afterEach(() => {
    widgetHolder.remove();
    vi.restoreAllMocks();
  });

  it('marks the frame as reloading when it moves the frame to the new body', () => {
    restoreWidgetInDOM(newBody);

    expect(newBody.querySelector('#cw-widget-holder')).toBe(widgetHolder);
    expect(IFrameHelper.markFrameReloading).toHaveBeenCalledTimes(1);
  });

  it('does not mark the frame as reloading when the new body already has the frame', () => {
    const newHolder = document.createElement('div');
    newHolder.id = 'cw-widget-holder';
    newBody.appendChild(newHolder);

    restoreWidgetInDOM(newBody);

    expect(IFrameHelper.markFrameReloading).not.toHaveBeenCalled();
  });
});
