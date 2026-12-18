class ApplicationRecord < ActiveRecord::Base
  MAX_STRING_COLUMN_LENGTH = 255
  MAX_TEXT_COLUMN_LENGTH = 20_000

  include Events::Types
  self.abstract_class = true
  connects_to database: { writing: :primary, reading: :primary_replica }

  before_validation :validates_column_content_length

  # Callers with the same namespace and key run one after the other. The lock ends with the surrounding transaction.
  # Postgres names these locks with 32-bit numbers, so a text key is hashed into one.
  def self.advisory_transaction_lock(namespace, key)
    key = Digest::SHA256.digest(key).unpack1('l>') if key.is_a?(String)
    lock = Arel::Nodes::NamedFunction.new('pg_advisory_xact_lock', [Arel::Nodes.build_quoted(namespace), Arel::Nodes.build_quoted(key)])
    connection.select_value(Arel::SelectManager.new.project(lock))
  end

  # the models that exposed in email templates through liquid
  def droppables
    %w[Account Channel Conversation Inbox User Message]
  end

  # ModelDrop class should exist in app/drops
  def to_drop
    return unless droppables.include?(self.class.name)

    "#{self.class.name}Drop".constantize.new(self)
  end

  private

  # Generic validation for all columns of type string and text
  # Validates the length of the column to prevent DOS via large payloads
  # if a custom length validation is already present, skip the validation
  def validates_column_content_length
    self.class.columns.each do |column|
      check_and_validate_content_length(column) if column_of_type_string_or_text?(column)
    end
  end

  def column_of_type_string_or_text?(column)
    %i[string text].include?(column.type)
  end

  def check_and_validate_content_length(column)
    length_validator = self.class.validators_on(column.name).find { |v| v.kind == :length }
    validate_content_length(column) if length_validator.blank?
  end

  def validate_content_length(column)
    max_length = column.type == :text ? MAX_TEXT_COLUMN_LENGTH : MAX_STRING_COLUMN_LENGTH
    return if self[column.name].nil? || self[column.name].length <= max_length

    errors.add(column.name.to_sym, "is too long (maximum is #{max_length} characters)")
  end

  def normalize_empty_string_to_nil(attrs = [])
    attrs.each do |attr|
      self[attr] = nil if self[attr].blank?
    end
  end
end

ApplicationRecord.prepend_mod_with('ApplicationRecord')
