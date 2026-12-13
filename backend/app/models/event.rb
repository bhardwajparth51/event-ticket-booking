class Event < ApplicationRecord
  MAX_SEATS = 2_147_483_647
  MAX_TICKET_PRICE = BigDecimal("99999999.99")

  has_many :bookings, dependent: :restrict_with_error

  normalizes :event_code, with: ->(code) { code.strip.upcase }
  normalizes :name, :venue, :category, with: ->(value) { value.strip }

  validates :event_code, presence: true, uniqueness: { case_sensitive: false }
  validates :name, :venue, :category, :date_time, presence: true
  validates :ticket_price,
            presence: true,
            numericality: {
              greater_than_or_equal_to: 0,
              less_than_or_equal_to: MAX_TICKET_PRICE
            }
  validates :seats_available,
            presence: true,
            numericality: {
              only_integer: true,
              greater_than_or_equal_to: 0,
              less_than_or_equal_to: MAX_SEATS
            }

  scope :upcoming, -> { where("date_time > ?", Time.current).order(date_time: :asc, id: :asc) }
  scope :matching_name, ->(term) { where("name ILIKE ?", "%#{sanitize_sql_like(term)}%") }
  scope :matching_venue, ->(term) { where("venue ILIKE ?", "%#{sanitize_sql_like(term)}%") }
  scope :in_category, ->(category) { where("LOWER(category) = ?", category.downcase) }
end
