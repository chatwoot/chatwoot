import { inject, provide } from 'vue';

const DropdownMenuControl = Symbol('DropdownMenuControl');

export function useDropdownMenuContext() {
  const context = inject(DropdownMenuControl, null);

  if (context === null) {
    throw new Error(
      'Component is missing a parent <WootDropdownMenu /> component.'
    );
  }

  return context;
}

export function provideDropdownMenuContext(context) {
  provide(DropdownMenuControl, context);
}
