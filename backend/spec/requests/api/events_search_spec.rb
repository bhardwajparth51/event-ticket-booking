require "rails_helper"

RSpec.describe "GET /api/events/search", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user, role: "user") }
  let(:admin) { create(:user, role: "admin") }

  it "is publicly accessible and returns upcoming matching events ordered by date_time" do
    freeze_time do
      create(:event, event_code: "PAST1", name: "Summer Music Festival", date_time: 1.hour.ago)
      create(:event, event_code: "NOW1", name: "Summer Music Festival", date_time: Time.current)

      later = create(
        :event,
        event_code: "MUSICLATER",
        name: "Autumn Music Gala",
        venue: "Gurugram Arena",
        category: "Music",
        date_time: 5.days.from_now,
        ticket_price: BigDecimal("1500.00"),
        seats_available: 100
      )
      sooner = create(
        :event,
        event_code: "MUSICSOON",
        name: "Summer Music Festival",
        venue: "Delhi Convention Centre",
        category: "Music",
        date_time: 2.days.from_now,
        ticket_price: BigDecimal("800.00"),
        seats_available: 50
      )
      create(
        :event,
        event_code: "TECH1",
        name: "Technology Conference",
        venue: "Gurugram Hub",
        category: "Technology",
        date_time: 3.days.from_now,
        ticket_price: BigDecimal("500.00")
      )

      get "/api/events/search", params: { name: "music" }

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("application/json")
      expect(response.parsed_body).to eq(
        "events" => [
          {
            "id" => sooner.id,
            "event_code" => "MUSICSOON",
            "name" => "Summer Music Festival",
            "venue" => "Delhi Convention Centre",
            "category" => "Music",
            "date_time" => sooner.date_time.utc.iso8601,
            "ticket_price" => "800.00",
            "seats_available" => 50
          },
          {
            "id" => later.id,
            "event_code" => "MUSICLATER",
            "name" => "Autumn Music Gala",
            "venue" => "Gurugram Arena",
            "category" => "Music",
            "date_time" => later.date_time.utc.iso8601,
            "ticket_price" => "1500.00",
            "seats_available" => 100
          }
        ]
      )
    end
  end

  it "filters by venue, category, date range, price range, and combined criteria" do
    travel_to Time.utc(2027, 1, 1, 10, 0, 0) do
      match = create(
        :event,
        event_code: "MATCH1",
        name: "Summer Music Festival",
        venue: "Gurugram Kingdom of Dreams",
        category: "Concert",
        date_time: Time.utc(2027, 5, 15, 18, 0, 0),
        ticket_price: BigDecimal("1200.00")
      )
      create(
        :event,
        event_code: "WRONGPRICE",
        name: "Summer Music Festival",
        venue: "Gurugram Arena",
        category: "Concert",
        date_time: Time.utc(2027, 5, 15, 18, 0, 0),
        ticket_price: BigDecimal("2000.00")
      )
      create(
        :event,
        event_code: "WRONGDATE",
        name: "Summer Music Festival",
        venue: "Gurugram Arena",
        category: "Concert",
        date_time: Time.utc(2027, 7, 1, 12, 0, 0),
        ticket_price: BigDecimal("1200.00")
      )
      create(
        :event,
        event_code: "WRONGCAT",
        name: "Summer Music Workshop",
        venue: "Gurugram Arena",
        category: "Workshop",
        date_time: Time.utc(2027, 5, 15, 18, 0, 0),
        ticket_price: BigDecimal("1200.00")
      )

      get "/api/events/search", params: {
        name: "music",
        venue: "gurugram",
        category: "concert",
        start_date: "2027-01-01",
        end_date: "2027-06-30",
        min_price: "100",
        max_price: "1500"
      }

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.fetch("events").pluck("id")).to eq([ match.id ])
    end
  end
end
