class DataExportPolicy < ApplicationPolicy
  def index?
    ContactPolicy.new(user_context, Contact).export?
  end

  def create?
    index?
  end

  def show?
    record.account_id == account.id && (record.data_type == 'conversations' ? conversations? : index?)
  end

  def conversations?
    account_user.administrator?
  end

  def preview?
    conversations? && account.feature_enabled?('reports')
  end

  def retry?
    show? && (record.data_type == 'contacts' || account.feature_enabled?('reports'))
  end

  def download?
    show?
  end

  def rerun?
    record.data_type == 'contacts' && show?
  end

  class Scope < Scope
    def resolve
      types = []
      types << 'contacts' if ContactPolicy.new(user_context, Contact).export?
      types << 'conversations' if DataExportPolicy.new(user_context, DataExport).conversations?
      scope.where(account_id: account.id, data_type: types)
    end
  end
end
