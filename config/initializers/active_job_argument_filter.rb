module ActiveJobArgumentFilter
  FILTER = ActiveSupport::ParameterFilter.new([:secret, :password, :api_key, :otp_code, :certificate, /(?<!website_)token/i])

  private

  def args_info(job)
    return super unless job.class.log_arguments?

    super(job.dup.tap { |copy| copy.arguments = job.arguments.map { |argument| filter_job_argument(argument) } })
  end

  def filter_job_argument(argument)
    case argument
    when Hash then FILTER.filter(argument)
    when Array then argument.map { |item| filter_job_argument(item) }
    else argument
    end
  end
end

ActiveSupport.on_load(:active_job) do
  ActiveJob::LogSubscriber.prepend(ActiveJobArgumentFilter)
end
