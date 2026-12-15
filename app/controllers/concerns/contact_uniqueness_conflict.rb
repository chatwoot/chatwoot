# Two requests saving the same email or identifier at once can both pass the uniqueness
# validation, and the second insert then hits the unique index. Answer it with the same 422
# a plain duplicate gets, instead of a 500 that API clients retry.
module ContactUniquenessConflict
  extend ActiveSupport::Concern

  included do
    rescue_from ActiveRecord::RecordNotUnique, with: :render_contact_uniqueness_conflict
  end

  private

  def render_contact_uniqueness_conflict(exception)
    # The other request has committed by now, so validating again finds the duplicate.
    return render_record_invalid(ActiveRecord::RecordInvalid.new(@contact)) if @contact&.invalid?

    log_handled_error(exception)
    render json: { message: I18n.t('errors.contacts.duplicate') }, status: :unprocessable_entity
  end
end
