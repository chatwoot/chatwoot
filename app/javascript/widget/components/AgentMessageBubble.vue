<script>
import { useMessageFormatter } from 'shared/composables/useMessageFormatter';
import ChatCard from 'shared/components/ChatCard.vue';
import ChatForm from 'shared/components/ChatForm.vue';
import ChatOptions from 'shared/components/ChatOptions.vue';
import ChatArticle from './template/Article.vue';
import EmailInput from './template/EmailInput.vue';
import CustomerSatisfaction from 'shared/components/CustomerSatisfaction.vue';
import IntegrationCard from './template/IntegrationCard.vue';
import ChatBlocks from './template/ChatBlocks.vue';
import TranslatingContent from './TranslatingContent.vue';

export default {
  name: 'AgentMessageBubble',
  components: {
    TranslatingContent,
    ChatArticle,
    ChatCard,
    ChatForm,
    ChatOptions,
    EmailInput,
    CustomerSatisfaction,
    IntegrationCard,
    ChatBlocks,
  },
  props: {
    message: { type: String, default: null },
    translating: { type: Boolean, default: false },
    translated: { type: Boolean, default: false },
    contentType: { type: String, default: null },
    messageType: { type: Number, default: null },
    messageId: { type: Number, default: null },
    messageContentAttributes: {
      type: Object,
      default: () => {},
    },
  },
  setup() {
    const { formatMessage, getPlainText, truncateMessage, highlightContent } =
      useMessageFormatter();
    return {
      formatMessage,
      getPlainText,
      truncateMessage,
      highlightContent,
    };
  },
  data() {
    return { showingOriginal: false };
  },
  computed: {
    originalText() {
      const translations = this.messageContentAttributes?.translations || {};
      return Object.values(translations)[0] || '';
    },
    hasOriginal() {
      return this.translated && !this.translating && !!this.originalText;
    },
    displayedMessage() {
      return this.showingOriginal ? this.originalText : this.message;
    },
    isTemplate() {
      return this.messageType === 3;
    },
    isTemplateEmail() {
      return this.contentType === 'input_email';
    },
    isCards() {
      return this.contentType === 'cards';
    },
    isOptions() {
      return this.contentType === 'input_select';
    },
    isForm() {
      return this.contentType === 'form';
    },
    isArticle() {
      return this.contentType === 'article';
    },
    isCSAT() {
      return this.contentType === 'input_csat';
    },
    isIntegrations() {
      return this.contentType === 'integrations';
    },
    // Bots can attach generic blocks to a message; the text stays the fallback.
    blocks() {
      const blocks = this.messageContentAttributes?.blocks;
      return Array.isArray(blocks) && blocks.length ? blocks : null;
    },
  },
  methods: {
    async onResponse(messageResponse) {
      try {
        await this.$store.dispatch('message/update', messageResponse);
      } catch (error) {
        // Ignore error
      }
    },
    onOptionSelect(selectedOption) {
      this.onResponse({
        submittedValues: [selectedOption],
        messageId: this.messageId,
      });
    },
    onFormSubmit(formValues) {
      const formValuesAsArray = Object.keys(formValues).map(key => ({
        name: key,
        value: formValues[key],
      }));
      this.onResponse({
        submittedValues: formValuesAsArray,
        messageId: this.messageId,
      });
    },
  },
};
</script>

<template>
  <div class="chat-bubble-wrap">
    <div
      v-if="
        !isCards && !isOptions && !isForm && !isArticle && !isCards && !isCSAT
      "
      class="chat-bubble agent bg-n-background dark:bg-n-solid-3 text-n-slate-12"
    >
      <TranslatingContent :translating="translating" :translated="hasOriginal">
        <div
          v-dompurify-html="formatMessage(displayedMessage, false)"
          class="message-content text-n-slate-12 [&>ul:not(:last-child)]:mb-4 [&>ol:not(:last-child)]:mb-4"
        />
      </TranslatingContent>
      <button
        v-if="hasOriginal"
        type="button"
        class="mt-1 flex items-center gap-1 text-xs text-n-iris-11"
        @click="showingOriginal = !showingOriginal"
      >
        <span class="i-lucide-sparkles size-3" aria-hidden="true" />
        <template v-if="showingOriginal">{{ $t('VIEW_TRANSLATION') }}</template>
        <template v-else>{{ $t('VIEW_ORIGINAL') }}</template>
      </button>
      <EmailInput
        v-if="isTemplateEmail"
        :message-id="messageId"
        :message-content-attributes="messageContentAttributes"
      />

      <IntegrationCard
        v-if="isIntegrations"
        :message-id="messageId"
        :meeting-data="messageContentAttributes.data"
      />
    </div>
    <ChatBlocks v-if="blocks" :blocks="blocks" />
    <div v-if="isOptions">
      <ChatOptions
        :title="message"
        :options="messageContentAttributes.items"
        :hide-fields="!!messageContentAttributes.submitted_values"
        @option-select="onOptionSelect"
      />
    </div>
    <ChatForm
      v-if="isForm && !messageContentAttributes.submitted_values"
      :items="messageContentAttributes.items"
      :button-label="messageContentAttributes.button_label"
      :submitted-values="messageContentAttributes.submitted_values"
      @submit="onFormSubmit"
    />
    <div v-if="isCards">
      <ChatCard
        v-for="item in messageContentAttributes.items"
        :key="item.title"
        :media-url="item.media_url"
        :title="item.title"
        :description="item.description"
        :actions="item.actions"
      />
    </div>
    <div v-if="isArticle">
      <ChatArticle :items="messageContentAttributes.items" />
    </div>
    <CustomerSatisfaction
      v-if="isCSAT"
      :message-content-attributes="messageContentAttributes.submitted_values"
      :display-type="messageContentAttributes.display_type"
      :message="message"
      :message-id="messageId"
    />
  </div>
</template>
