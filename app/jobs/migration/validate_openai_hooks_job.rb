class Migration::ValidateOpenaiHooksJob < ApplicationJob
  queue_as :async_database_migration

  class UnverifiedHooksError < StandardError; end

  def perform(account: nil)
    scope = Integrations::Hook.where(app_id: 'openai', status: 'enabled')
    scope = scope.where(account_id: account.id) if account

    stats = { checked: 0, destroyed: 0, unverified: 0 }
    scope.find_each { |hook| check_hook(hook, stats) }

    Rails.logger.info("[openai-backfill] completed #{stats.inspect}")
    # A hook we could not check is not a hook we validated. Fail so the job is
    # retried instead of finishing as if every remaining hook had a good key.
    raise UnverifiedHooksError, "#{stats[:unverified]} OpenAI hooks could not be verified" if stats[:unverified].positive?

    stats
  end

  private

  def check_hook(hook, stats)
    stats[:checked] += 1

    case Integrations::Openai::KeyValidator.status(hook.settings&.dig('api_key'))
    when :invalid then destroy_hook(hook, stats)
    when :unverified then mark_unverified(hook, stats)
    end
  end

  def destroy_hook(hook, stats)
    AdministratorNotifications::IntegrationsNotificationMailer.with(account: hook.account).openai_disconnect.deliver_later
    hook.destroy!
    stats[:destroyed] += 1
    Rails.logger.warn("[openai-backfill] destroyed hook_id=#{hook.id} account_id=#{hook.account_id}")
  end

  def mark_unverified(hook, stats)
    stats[:unverified] += 1
    Rails.logger.warn("[openai-backfill] unverified hook_id=#{hook.id} account_id=#{hook.account_id}")
  end
end
