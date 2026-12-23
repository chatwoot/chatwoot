class Captain::Tools::StripeFindCustomerTool < Captain::Tools::StripeBaseTool
  description "Find the customer's Stripe billing profile. It uses the email the customer verified in this conversation, " \
              'so it takes no input.'

  def read_only?
    true
  end

  private

  def stripe_result(session)
    { customers: session.customers.map { |customer| { name: customer.name, email: customer.email, customer_since: created_on(customer) } } }.to_json
  end

  def created_on(customer)
    Time.zone.at(customer.created).to_date.iso8601
  end
end
