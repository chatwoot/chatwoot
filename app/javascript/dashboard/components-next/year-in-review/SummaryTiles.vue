<script setup>
const props = defineProps({
  // Conversations, shown as one phrase across the top: { value, unit, detail, icon }.
  highlight: {
    type: Object,
    default: null,
  },
  // The other stats: { key, value, label, icon, chip }.
  tiles: {
    type: Array,
    required: true,
  },
});
const MOBILE_COLUMNS = 2;
const DESKTOP_COLUMNS = 3;

// The last tile stretches to fill its row, so the grid never ends with a gap.
const lastTileSpan = index => {
  if (index !== props.tiles.length - 1) return '';
  const classes = [];
  if (props.tiles.length % MOBILE_COLUMNS === 1) classes.push('col-span-2');
  const desktopRemainder = props.tiles.length % DESKTOP_COLUMNS;
  if (desktopRemainder === 1) classes.push('md:col-span-3');
  else if (desktopRemainder === 2) classes.push('md:col-span-2');
  else classes.push('md:col-span-1');
  return classes;
};
</script>

<!-- The year's stats inside the summary bubble: conversations across the top,
     then a tile per stat with its slide's icon and color. -->
<template>
  <ul
    class="grid grid-cols-2 gap-1.5 p-0 m-0 mt-3 list-none md:grid-cols-3 md:gap-1.5 md:mt-3.5"
  >
    <li
      v-if="highlight"
      class="flex items-center col-span-full gap-3 p-2.5 rounded-xl md:px-3.5 md:py-2.5 md:rounded-2xl bg-n-violet-4"
    >
      <span
        class="grid flex-shrink-0 rounded-lg md:rounded-xl place-items-center size-8 md:size-9 bg-n-solid-1 text-n-violet-11"
      >
        <i :class="highlight.icon" class="size-4 md:size-5" />
      </span>
      <div class="min-w-0">
        <p class="m-0 leading-tight whitespace-nowrap text-n-slate-12">
          <span class="text-2xl tracking-tight font-640">
            {{ highlight.value }}
          </span>
          <span class="text-base font-640 ms-1.5">
            {{ highlight.unit }}
          </span>
        </p>
        <p
          v-if="highlight.detail"
          class="m-0 mt-0.5 text-xs leading-snug md:mt-1 md:text-sm font-420 text-n-slate-11"
        >
          {{ highlight.detail }}
        </p>
      </div>
    </li>
    <li
      v-for="(tile, index) in tiles"
      :key="tile.key"
      :class="lastTileSpan(index)"
      class="flex flex-col min-w-0 gap-1.5 px-3 py-2 rounded-xl md:gap-2 md:px-3.5 md:py-2.5 md:rounded-2xl bg-n-slate-2"
    >
      <span
        class="grid flex-shrink-0 rounded-md md:rounded-lg place-items-center size-6 md:size-7"
        :class="tile.chip"
      >
        <i :class="tile.icon" class="size-3.5 md:size-4" />
      </span>
      <div class="min-w-0">
        <p
          class="m-0 text-lg tracking-tight truncate font-640 leading-tight text-n-slate-12"
        >
          {{ tile.value }}
        </p>
        <p
          class="m-0 mt-0.5 text-xs leading-snug truncate md:text-sm font-420 text-n-slate-11"
        >
          {{ tile.label }}
        </p>
      </div>
    </li>
  </ul>
</template>
