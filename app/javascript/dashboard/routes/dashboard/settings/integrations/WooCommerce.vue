<script setup>
import { onMounted, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import WooCommerceAPI from 'dashboard/api/integrations/woocommerce';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import Input from 'dashboard/components-next/input/Input.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import SettingsLayout from '../SettingsLayout.vue';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';

const { t } = useI18n();

const stores = ref([]);
const isLoading = ref(true);
const isSaving = ref(false);
const errorMessage = ref('');
const editingStoreId = ref(null);

const emptyForm = () => ({
  name: '',
  store_url: '',
  consumer_key: '',
  consumer_secret: '',
});

const form = reactive(emptyForm());

const apiError = (error, fallback) => error.response?.data?.error || fallback;

const resetForm = () => {
  editingStoreId.value = null;
  Object.assign(form, emptyForm());
};

const refreshStores = async () => {
  const { data } = await WooCommerceAPI.getStores();
  stores.value = data.stores || [];
};

const loadStores = async () => {
  isLoading.value = true;
  errorMessage.value = '';
  try {
    await refreshStores();
  } catch (error) {
    errorMessage.value = apiError(
      error,
      t('INTEGRATION_SETTINGS.WOOCOMMERCE.LOAD_ERROR')
    );
  } finally {
    isLoading.value = false;
  }
};

const saveStore = async () => {
  isSaving.value = true;
  errorMessage.value = '';
  const payload = {
    name: form.name,
    store_url: form.store_url,
    consumer_key: form.consumer_key,
    consumer_secret: form.consumer_secret,
  };

  try {
    if (editingStoreId.value) {
      await WooCommerceAPI.updateStore(editingStoreId.value, payload);
    } else {
      await WooCommerceAPI.createStore(payload);
    }
    resetForm();
    await refreshStores();
  } catch (error) {
    errorMessage.value = apiError(
      error,
      t('INTEGRATION_SETTINGS.WOOCOMMERCE.SAVE_ERROR')
    );
  } finally {
    isSaving.value = false;
  }
};

const editStore = store => {
  editingStoreId.value = store.id;
  form.name = store.name;
  form.store_url = store.store_url;
  form.consumer_key = store.consumer_key;
  form.consumer_secret = '';
  errorMessage.value = '';
};

const disconnectStore = async id => {
  errorMessage.value = '';
  try {
    await WooCommerceAPI.deleteStore(id);
    if (editingStoreId.value === id) {
      resetForm();
    }
    await refreshStores();
  } catch (error) {
    errorMessage.value = apiError(
      error,
      t('INTEGRATION_SETTINGS.WOOCOMMERCE.DISCONNECT_ERROR')
    );
  }
};

onMounted(() => {
  loadStores();
});
</script>

<template>
  <SettingsLayout :is-loading="isLoading">
    <template #header>
      <BaseSettingsHeader
        :title="t('INTEGRATION_SETTINGS.WOOCOMMERCE.HEADER')"
        :description="t('INTEGRATION_SETTINGS.WOOCOMMERCE.DESCRIPTION')"
        :feature-name="FEATURE_FLAGS.WOOCOMMERCE"
        :back-button-label="t('INTEGRATION_SETTINGS.HEADER')"
      />
    </template>
    <template #body>
      <div class="flex flex-col gap-6">
        <p v-if="errorMessage" role="alert" class="m-0 text-sm text-n-ruby-11">
          {{ errorMessage }}
        </p>

        <section v-if="stores.length" class="flex flex-col gap-3">
          <h3 class="m-0 text-heading-3 text-n-slate-12">
            {{ t('INTEGRATION_SETTINGS.WOOCOMMERCE.CONNECTED_STORES') }}
          </h3>
          <div
            v-for="store in stores"
            :key="store.id"
            class="flex flex-col gap-3 rounded-xl bg-n-card p-4 outline outline-1 outline-n-container sm:flex-row sm:items-center sm:justify-between"
          >
            <div class="min-w-0">
              <p class="m-0 text-heading-3 text-n-slate-12">
                {{ store.name }}
              </p>
              <p class="m-0 truncate text-body-main text-n-slate-11">
                {{ store.store_url }}
              </p>
            </div>
            <div class="flex gap-2">
              <Button
                faded
                slate
                :label="t('INTEGRATION_SETTINGS.WOOCOMMERCE.EDIT')"
                :disabled="isSaving"
                @click="editStore(store)"
              />
              <Button
                faded
                ruby
                :label="t('INTEGRATION_SETTINGS.WOOCOMMERCE.DISCONNECT')"
                :disabled="isSaving"
                @click="disconnectStore(store.id)"
              />
            </div>
          </div>
        </section>

        <p v-else class="m-0 text-body-main text-n-slate-11">
          {{ t('INTEGRATION_SETTINGS.WOOCOMMERCE.EMPTY') }}
        </p>

        <form
          class="flex flex-col gap-4 rounded-xl bg-n-card p-4 outline outline-1 outline-n-container"
          @submit.prevent="saveStore"
        >
          <h3 class="m-0 text-heading-3 text-n-slate-12">
            {{
              editingStoreId
                ? t('INTEGRATION_SETTINGS.WOOCOMMERCE.EDIT_STORE')
                : t('INTEGRATION_SETTINGS.WOOCOMMERCE.ADD_STORE')
            }}
          </h3>
          <Input
            v-model="form.name"
            :label="t('INTEGRATION_SETTINGS.WOOCOMMERCE.NAME')"
          />
          <Input
            v-model="form.store_url"
            :label="t('INTEGRATION_SETTINGS.WOOCOMMERCE.STORE_URL')"
            :placeholder="
              t('INTEGRATION_SETTINGS.WOOCOMMERCE.STORE_URL_PLACEHOLDER')
            "
            :message="t('INTEGRATION_SETTINGS.WOOCOMMERCE.STORE_URL_HELP')"
          />
          <Input
            v-model="form.consumer_key"
            :label="t('INTEGRATION_SETTINGS.WOOCOMMERCE.CONSUMER_KEY')"
          />
          <Input
            v-model="form.consumer_secret"
            type="password"
            :label="t('INTEGRATION_SETTINGS.WOOCOMMERCE.CONSUMER_SECRET')"
            :message="
              t('INTEGRATION_SETTINGS.WOOCOMMERCE.CONSUMER_SECRET_HELP')
            "
            autocomplete="new-password"
          />
          <div class="flex gap-2">
            <Button
              type="submit"
              :label="
                editingStoreId
                  ? t('INTEGRATION_SETTINGS.WOOCOMMERCE.UPDATE')
                  : t('INTEGRATION_SETTINGS.WOOCOMMERCE.SAVE')
              "
              :disabled="isSaving"
              :is-loading="isSaving"
            />
            <Button
              v-if="editingStoreId"
              faded
              slate
              type="button"
              :label="t('INTEGRATION_SETTINGS.WOOCOMMERCE.CANCEL')"
              :disabled="isSaving"
              @click="resetForm"
            />
          </div>
        </form>
      </div>
    </template>
  </SettingsLayout>
</template>
