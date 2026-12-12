FactoryBot.define do
  factory :event do
    sequence(:event_code) { |n| "EVT#{1000 + n}" }
    name { "Technology Conference" }
    venue { "Delhi Convention Centre" }
    category { "Technology" }
    date_time { 1.week.from_now }
    ticket_price { BigDecimal("1500.00") }
    seats_available { 200 }
  end
end
