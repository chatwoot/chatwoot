import { ref } from 'vue';
import { useAlert } from 'dashboard/composables';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import BillingTrialAPI from 'dashboard/api/billingTrial';

export function useAddTrialCard() {
  const isOpeningCardForm = ref(false);

  const addCard = async () => {
    isOpeningCardForm.value = true;
    try {
      const { data } = await BillingTrialAPI.addCard();
      window.location = data.redirect_url;
    } catch (error) {
      useAlert(parseAPIErrorResponse(error));
      isOpeningCardForm.value = false;
    }
  };

  return { isOpeningCardForm, addCard };
}
