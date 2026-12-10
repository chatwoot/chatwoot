import { ref } from 'vue';
import { useAlert } from 'dashboard/composables';
import { parseAPIErrorResponse } from 'dashboard/store/utils/api';
import BillingTrialAPI from 'dashboard/api/billingTrial';

// Opens Stripe's hosted form for adding a card during a trial; the page stays put if the form can't be opened.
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
