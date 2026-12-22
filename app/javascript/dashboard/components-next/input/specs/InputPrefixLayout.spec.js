const dashboardFiles = import.meta.glob('/app/javascript/dashboard/**/*.vue', {
  query: '?raw',
  import: 'default',
  eager: true,
});

const prefixConsumers = Object.entries(dashboardFiles).filter(([, source]) =>
  source.includes('<template #prefix>')
);

describe('auto-direction Input with prefix slots', () => {
  it('keeps automatic text direction on the input', () => {
    const inputSource =
      dashboardFiles[
        '/app/javascript/dashboard/components-next/input/Input.vue'
      ];

    expect(inputSource).toContain('dir="auto"');
  });

  it('finds the existing prefix-slot consumers', () => {
    expect(prefixConsumers.length).toBeGreaterThanOrEqual(13);
  });

  it.each(prefixConsumers)(
    '%s anchors prefix padding to the wrapper layout direction',
    (_path, source) => {
      // `ps-*` / `pe-*` on an input with dir="auto" resolve against the text
      // direction and can slide beneath a prefix icon positioned on the RTL
      // wrapper. Prefix-slot inputs must use ltr:/rtl: physical padding.
      expect(source).not.toMatch(/!p[se]-/);
    }
  );
});
