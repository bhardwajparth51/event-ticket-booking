class Booking < ApplicationRecord
  MAX_TICKETS = Event::MAX_SEATS
  MAX_TICKET_PRICE = Event::MAX_TICKET_PRICE
  MAX_TOTAL_PRICE = MAX_TICKET_PRICE * MAX_TICKETS

  belongs_to :user
  belongs_to :event

  enum :status, { confirmed: "confirmed", cancelled: "cancelled" }, default: :confirmed, validate: true

  validates :tickets,
            presence: true,
            numericality: {
              only_integer: true,
              greater_than_or_equal_to: 1,
              less_than_or_equal_to: MAX_TICKETS
            }
  validates :ticket_price,
            presence: true,
            numericality: {
              greater_than_or_equal_to: 0,
              less_than_or_equal_to: MAX_TICKET_PRICE
            }
  validates :total_price,
            presence: true,
            numericality: {
              greater_than_or_equal_to: 0,
              less_than_or_equal_to: MAX_TOTAL_PRICE
            }
  validates :booked_at, presence: true
end
