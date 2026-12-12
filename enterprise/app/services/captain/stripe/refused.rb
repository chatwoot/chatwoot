# A Stripe request Captain did not send. The message tells the model why, and what to do next.
class Captain::Stripe::Refused < StandardError; end
