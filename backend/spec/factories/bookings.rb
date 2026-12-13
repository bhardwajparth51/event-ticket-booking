FactoryBot.define do
  factory :booking do
    user
    event
    tickets { 2 }
    ticket_price { event&.ticket_price || BigDecimal("1500.00") }
    total_price { (ticket_price || BigDecimal("1500.00")) * (tickets || 1) }
    booked_at { Time.current }
    status { "confirmed" }
  end
end
