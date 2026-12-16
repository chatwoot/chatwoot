class Captain::Tools::StripeInvoiceListTool < Captain::Tools::StripeBaseTool
  description "List the customer's recent Stripe invoices, with the total, amount due, status and invoice link of each. " \
              'It uses the email the customer verified in this conversation, so it takes no input.'

  def read_only?
    true
  end

  private

  def stripe_result(session)
    { invoices: session.billing.invoices }.to_json
  end
end
