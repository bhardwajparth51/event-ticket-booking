class ApplicationController < ActionController::API
  include Authentication

  private

  def format_decimal(amount)
    whole, fraction = amount.to_d.round(2).to_s("F").split(".", 2)
    "#{whole}.#{fraction.ljust(2, '0')}"
  end
end
