class ApplicationJob < ActiveJob::Base
  # An unlicensed on-prem installation does no background work, except the licensing jobs that restore it.
  before_perform do |job|
    throw :abort unless job.class.name.to_s.start_with?('Licensing::') || Licensing::Installation.operational?
  end

  # https://api.rubyonrails.org/v5.2.1/classes/ActiveJob/Exceptions/ClassMethods.html
  discard_on ActiveJob::DeserializationError do |job, error|
    Rails.logger.info("Skipping #{job.class} with #{
      job.instance_variable_get(:@serialized_arguments)
    } because of ActiveJob::DeserializationError (#{error.message})")
  end
end
