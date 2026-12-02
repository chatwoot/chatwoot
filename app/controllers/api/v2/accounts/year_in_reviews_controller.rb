class Api::V2::Accounts::YearInReviewsController < Api::V1::Accounts::BaseController
  include TimezoneHelper

  YEAR = 2026

  def show
    time_zone = timezone_name_from_params(params[:timezone], nil)
    cache_key = ['year_in_review', Current.account.id, Current.user.id, YEAR, time_zone]

    data = Rails.cache.fetch(cache_key, expires_in: 1.hour) do
      YearInReviewBuilder.new(account: Current.account, user: Current.user, year: YEAR, time_zone: time_zone).build
    end

    render json: data
  end
end
