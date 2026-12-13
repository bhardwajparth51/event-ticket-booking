require "rails_helper"

RSpec.describe "GET /api/events", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  it "returns upcoming events ordered ascending by date_time without authentication" do
    freeze_time do
      create(:event, event_code: "PAST1", date_time: 1.minute.ago)
      create(:event, event_code: "NOW1", date_time: Time.current)
      later = create(
        :event,
        event_code: "LATER1",
        name: "Music Festival",
        venue: "Mumbai Arena",
        category: "Concert",
        date_time: 3.days.from_now,
        ticket_price: BigDecimal("2500.00"),
        seats_available: 120
      )
      sooner = create(
        :event,
        event_code: "SOONER1",
        name: "Ruby Meetup",
        venue: "Bengaluru Hub",
        category: "Conference",
        date_time: 1.hour.from_now,
        ticket_price: BigDecimal("0.00"),
        seats_available: 50
      )

      get "/api/events"

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("application/json")
      expect(response.parsed_body).to eq(
        "events" => [
          {
            "id" => sooner.id,
            "event_code" => "SOONER1",
            "name" => "Ruby Meetup",
            "venue" => "Bengaluru Hub",
            "category" => "Conference",
            "date_time" => sooner.date_time.utc.iso8601,
            "ticket_price" => "0.00",
            "seats_available" => 50
          },
          {
            "id" => later.id,
            "event_code" => "LATER1",
            "name" => "Music Festival",
            "venue" => "Mumbai Arena",
            "category" => "Concert",
            "date_time" => later.date_time.utc.iso8601,
            "ticket_price" => "2500.00",
            "seats_available" => 120
          }
        ]
      )
    end
  end

  it "returns an empty events array when there are no upcoming events" do
    freeze_time do
      create(:event, event_code: "PASTONLY", date_time: 1.day.ago)

      get "/api/events"

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq("events" => [])
    end
  end

  it "serializes decimal ticket_price values with exact two-decimal BigDecimal formatting without float conversion" do
    freeze_time do
      create(:event, event_code: "PENNY1", date_time: 1.hour.from_now, ticket_price: BigDecimal("0.01"))
      create(:event, event_code: "TENS1", date_time: 2.hours.from_now, ticket_price: BigDecimal("10.10"))
      create(:event, event_code: "MAXP1", date_time: 3.hours.from_now, ticket_price: BigDecimal("99999999.99"))

      expect_any_instance_of(Api::EventsController).not_to receive(:format)

      get "/api/events"

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.fetch("events").pluck("ticket_price")).to eq(
        [ "0.01", "10.10", "99999999.99" ]
      )
    end
  end
end
