module MailDeliveryJobLogFilter
  FILTER = ActiveSupport::ParameterFilter.new([:secret, :password, :redirect_url, /(?<!website_)token/i])
  MASK = ActiveSupport::ParameterFilter::FILTERED

  private

  def args_info(job)
    return super unless job.is_a?(ActionMailer::MailDeliveryJob)

    super(job.dup.tap { |copy| copy.arguments = job.arguments.map { |argument| filter_delivery_argument(argument) } })
  end

  def filter_delivery_argument(argument)
    return argument unless argument.is_a?(Hash)

    argument.to_h do |key, value|
      [key, key == :args ? Array(value).map { |mail_argument| filter_mail_argument(mail_argument) } : filter_mail_hash(value)]
    end
  end

  def filter_mail_argument(argument)
    case argument
    when String then MASK
    when Array then argument.map { |item| filter_mail_argument(item) }
    else filter_mail_hash(argument)
    end
  end

  def filter_mail_hash(value)
    value.is_a?(Hash) ? FILTER.filter(value) : value
  end
end

ActiveSupport.on_load(:active_job) do
  ActiveJob::LogSubscriber.prepend(MailDeliveryJobLogFilter)
end
