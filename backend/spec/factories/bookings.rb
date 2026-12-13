FactoryBot.define do
  factory :booking do
    user
    event
    tickets { 2 }
    ticket_price { event.ticket_price }
    total_price { ticket_price * tickets }
    booked_at { Time.current }
    status { "confirmed" }
  end
end
