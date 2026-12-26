<script>
import FluentIcon from 'shared/components/FluentIcon/Index.vue';
import { isolateNumbers } from 'shared/helpers/bidiNumbers';
import { getTextDirection } from 'shared/helpers/textDirection';

export default {
  name: 'FooterReplyTo',
  components: { FluentIcon },
  props: {
    inReplyTo: {
      type: Object,
      default: () => {},
    },
  },
  emits: ['dismiss'],
  setup() {
    return { getTextDirection, isolateNumbers };
  },
  computed: {
    replyToAttachment() {
      if (!this.inReplyTo?.attachments?.length) {
        return '';
      }

      const [{ file_type: fileType } = {}] = this.inReplyTo.attachments;
      return this.$t(`ATTACHMENTS.${fileType}.CONTENT`);
    },
  },
};
</script>

<template>
  <div
    class="mb-2.5 rounded-[7px] bg-n-slate-3 px-2 py-1.5 text-sm text-n-slate-11 flex items-center gap-2"
  >
    <div class="flex items-center flex-grow min-w-0 gap-1">
      <strong class="flex-shrink-0">
        {{ $t('FOOTER_REPLY_TO.REPLY_TO') }}
      </strong>
      <span :dir="getTextDirection(inReplyTo.content)" class="truncate">
        {{ isolateNumbers(inReplyTo.content) || replyToAttachment }}
      </span>
    </div>
    <button
      class="items-end flex-shrink-0 p-1 rounded-md hover:bg-n-slate-5"
      @click="$emit('dismiss')"
    >
      <FluentIcon icon="dismiss" size="12" />
    </button>
  </div>
</template>
