class Api::V2::Accounts::YearInReviewsController < Api::V1::Accounts::BaseController
  def show
    review = Current.account_user.year_in_reviews.find_by!(year: YearInReview::CURRENT_YEAR)

    render json: review.data
  end
end
