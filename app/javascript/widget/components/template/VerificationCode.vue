<script setup>
import { computed, ref, watch, watchPostEffect } from 'vue';

const props = defineProps({
  title: { type: String, default: '' },
  note: { type: String, default: '' },
  error: { type: String, default: '' },
  isChecking: { type: Boolean, default: false },
  autofocus: { type: Boolean, default: false },
});

const emit = defineEmits(['submit']);

const CODE_LENGTH = 6;

const code = ref('');
const isFocused = ref(false);
const inputRef = ref(null);
const failures = ref(0);

const digits = computed(() =>
  Array.from({ length: CODE_LENGTH }, (_, index) => code.value[index] || '')
);

const boxClass = index => {
  const activeIndex = Math.min(code.value.length, CODE_LENGTH - 1);
  if (isFocused.value && index === activeIndex) {
    return 'outline-2 outline-n-brand';
  }
  return props.error
    ? 'outline-1 outline-n-ruby-8'
    : 'outline-1 outline-n-weak';
};

const onInput = event => {
  code.value = event.target.value.replace(/\D/g, '').slice(0, CODE_LENGTH);
  event.target.value = code.value;
  if (code.value.length === CODE_LENGTH) emit('submit', { code: code.value });
};

watch(
  () => props.isChecking,
  isChecking => {
    if (isChecking) return;
    code.value = '';
    failures.value += 1;
  }
);

watchPostEffect(() => {
  if (props.autofocus && !props.isChecking) {
    inputRef.value.focus({ preventScroll: true });
  }
});
</script>

<template>
  <div
    class="!flex flex-col gap-3 w-full !max-w-sm !p-4 chat-bubble agent bg-n-background dark:bg-n-solid-3 text-n-slate-12"
  >
    <div class="flex flex-col gap-0.5">
      <span class="text-sm font-medium text-n-slate-12">{{ title }}</span>
      <span class="text-sm text-n-slate-11">{{ note }}</span>
    </div>
    <div>
      <div class="relative w-fit" :class="{ 'opacity-50': isChecking }">
        <input
          ref="inputRef"
          :value="code"
          type="text"
          inputmode="numeric"
          autocomplete="one-time-code"
          class="absolute inset-0 w-full h-full opacity-0 reset-base cursor-text"
          :maxlength="CODE_LENGTH"
          :aria-label="title"
          :disabled="isChecking"
          @input="onInput"
          @focus="isFocused = true"
          @blur="isFocused = false"
        />
        <div
          :key="failures"
          class="flex gap-2"
          :class="{ 'motion-safe:animate-shake': failures }"
          aria-hidden="true"
        >
          <span
            v-for="(digit, index) in digits"
            :key="index"
            class="flex justify-center items-center w-10 h-12 text-xl font-semibold rounded-lg outline -outline-offset-1 text-n-slate-12 dark:bg-n-alpha-2"
            :class="boxClass(index)"
          >
            {{ digit }}
          </span>
        </div>
      </div>
      <div
        class="grid transition-[grid-template-rows] duration-300 ease-out motion-reduce:transition-none"
        :class="error ? 'grid-rows-[1fr]' : 'grid-rows-[0fr]'"
      >
        <div class="overflow-hidden min-h-0">
          <span
            role="alert"
            class="block pt-3 text-sm transition-opacity text-n-ruby-11 motion-reduce:transition-none"
            :class="{ 'opacity-0': isChecking }"
          >
            {{ error }}
          </span>
        </div>
      </div>
    </div>
  </div>
</template>
