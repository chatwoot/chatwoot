class HookPolicy < ApplicationPolicy
  def create?
    @account_user.administrator?
  end

  def auth?
    create?
  end

  def complete_install?
    create?
  end

  def update?
    @account_user.administrator?
  end

  def process_event?
    true
  end

  def destroy?
    @account_user.administrator?
  end

  def stores?
    create?
  end

  def create_store?
    create?
  end

  def update_store?
    update?
  end

  def destroy_store?
    destroy?
  end
end
