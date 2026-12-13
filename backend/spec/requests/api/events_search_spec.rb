require "rails_helper"

RSpec.describe "GET /api/events/search", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user, role: "user") }
  let(:admin) { create(:user, role: "admin") }
  let(:user_headers) { { "Authorization" => "Bearer #{JsonWebToken.encode(user)}" } }
  let(:admin_headers) { { "Authorization" => "Bearer #{JsonWebToken.encode(admin)}" } }

  describe "public access and upcoming ordering" do
    it "allows anonymous, user, and admin callers and orders upcoming events by date_time then id" do
      freeze_time do
        create(:event, event_code: "PAST1", date_time: 1.second.ago)
        create(:event, event_code: "NOW1", date_time: Time.current)

        same_time = 2.days.from_now
        first_by_id = create(:event, event_code: "EVT1", date_time: same_time)
        second_by_id = create(:event, event_code: "EVT2", date_time: same_time)
        later = create(:event, event_code: "EVT3", date_time: 4.days.from_now)

        [ {}, user_headers, admin_headers ].each do |headers|
          get "/api/events/search", headers: headers

          expect(response).to have_http_status(:ok)
          expect(response.media_type).to eq("application/json")
          expect(response.parsed_body.fetch("events").pluck("id")).to eq(
            [ first_by_id.id, second_by_id.id, later.id ]
          )
        end
      end
    end
  end

  describe "text filters (name, venue, category)" do
    it "matches name case-insensitively by substring, trims whitespace, ignores blanks, and escapes SQL wildcards" do
      freeze_time do
        festival = create(:event, event_code: "FEST1", name: "Summer Music Festival")
        literal_percent = create(:event, event_code: "PCT1", name: "100% Live Show")
        non_percent = create(:event, event_code: "PCT2", name: "1000 Live Show")
        literal_underscore = create(:event, event_code: "UND1", name: "Tech_Conf 2027")
        non_underscore = create(:event, event_code: "UND2", name: "TechXConf 2027")

        get "/api/events/search", params: { name: "  MUSIC  " }
        expect(response).to have_http_status(:ok)
        expect(response.parsed_body.fetch("events").pluck("id")).to eq([ festival.id ])

        get "/api/events/search", params: { name: "Summer Music Festival" }
        expect(response.parsed_body.fetch("events").pluck("id")).to eq([ festival.id ])

        get "/api/events/search", params: { name: "nonexistent" }
        expect(response.parsed_body).to eq("events" => [])

        get "/api/events/search", params: { name: "   " }
        expect(response.parsed_body.fetch("events").size).to eq(5)

        get "/api/events/search", params: { name: "100%" }
        expect(response.parsed_body.fetch("events").pluck("id")).to eq([ literal_percent.id ])
        expect(response.parsed_body.fetch("events").pluck("id")).not_to include(non_percent.id)

        get "/api/events/search", params: { name: "Tech_Conf" }
        expect(response.parsed_body.fetch("events").pluck("id")).to eq([ literal_underscore.id ])
        expect(response.parsed_body.fetch("events").pluck("id")).not_to include(non_underscore.id)
      end
    end

    it "matches venue case-insensitively by substring with whitespace trimming" do
      freeze_time do
        gurugram = create(:event, event_code: "VEN1", venue: "Gurugram Kingdom of Dreams")
        create(:event, event_code: "VEN2", venue: "Mumbai Arena")

        get "/api/events/search", params: { venue: "  GURUGRAM  " }
        expect(response).to have_http_status(:ok)
        expect(response.parsed_body.fetch("events").pluck("id")).to eq([ gurugram.id ])

        get "/api/events/search", params: { venue: "Gurugram Kingdom of Dreams" }
        expect(response.parsed_body.fetch("events").pluck("id")).to eq([ gurugram.id ])

        get "/api/events/search", params: { venue: "Chennai" }
        expect(response.parsed_body).to eq("events" => [])
      end
    end

    it "matches category case-insensitively as an exact value with whitespace trimming" do
      freeze_time do
        concert = create(:event, event_code: "CAT1", category: "Concert")
        create(:event, event_code: "CAT2", category: "Concert Hall")

        get "/api/events/search", params: { category: "  CONCERT  " }
        expect(response).to have_http_status(:ok)
        expect(response.parsed_body.fetch("events").pluck("id")).to eq([ concert.id ])

        get "/api/events/search", params: { category: "conc" }
        expect(response.parsed_body).to eq("events" => [])
      end
    end

    it "rejects non-string, null-byte, and excessively long text filter parameters with 422" do
      [
        { name: [ "music" ] },
        { venue: { q: "delhi" } },
        { category: [ "concert" ] },
        { name: "mu\x00sic" },
        { venue: "del\x00hi" },
        { category: "con\x00cert" },
        { name: "a" * 256 }
      ].each do |invalid_params|
        get "/api/events/search", params: invalid_params

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body["errors"]).to be_present
      end
    end
  end

  describe "date range filters" do
    it "filters inclusively by start_date and end_date in the application timezone" do
      Time.use_zone("Asia/Kolkata") do
        travel_to Time.zone.local(2027, 1, 1, 9, 0, 0) do
          create(:event, event_code: "PAST", date_time: Time.zone.local(2026, 12, 31, 23, 59, 59))
          before_start = create(:event, event_code: "BEFORE", date_time: Time.zone.local(2027, 5, 14, 23, 59, 59))
          at_start = create(:event, event_code: "START", date_time: Time.zone.local(2027, 5, 15, 0, 0, 0))
          during_end = create(:event, event_code: "ENDDAY", date_time: Time.zone.local(2027, 5, 20, 23, 59, 59))
          at_exclusive_upper = create(:event, event_code: "AFTER", date_time: Time.zone.local(2027, 5, 21, 0, 0, 0))

          get "/api/events/search", params: { start_date: "2027-05-15", end_date: "2027-05-20" }
          expect(response).to have_http_status(:ok)
          expect(response.parsed_body.fetch("events").pluck("id")).to eq([ at_start.id, during_end.id ])

          get "/api/events/search", params: { start_date: "2027-05-15" }
          expect(response.parsed_body.fetch("events").pluck("id")).to eq(
            [ at_start.id, during_end.id, at_exclusive_upper.id ]
          )

          get "/api/events/search", params: { end_date: "2027-05-20" }
          expect(response.parsed_body.fetch("events").pluck("id")).to eq(
            [ before_start.id, at_start.id, during_end.id ]
          )

          get "/api/events/search", params: { start_date: "   ", end_date: "" }
          expect(response).to have_http_status(:ok)
          expect(response.parsed_body.fetch("events").size).to eq(4)
        end
      end
    end

    it "rejects invalid, impossible, non-string, and reversed date range parameters with 422" do
      [
        { start_date: "not-a-date" },
        { end_date: "2027/05/20" },
        { start_date: "2027-02-30" },
        { end_date: "2027-13-01" },
        { start_date: { year: "2027" } },
        { end_date: [ "2027-05-20" ] },
        { start_date: "2027-06-01", end_date: "2027-05-01" }
      ].each do |invalid_params|
        get "/api/events/search", params: invalid_params

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body["errors"]).to be_present
      end
    end
  end

  describe "price range filters" do
    it "filters inclusively by min_price and max_price using decimal boundaries" do
      freeze_time do
        free = create(:event, event_code: "FREE", ticket_price: BigDecimal("0.00"), date_time: 1.day.from_now)
        mid = create(:event, event_code: "MID", ticket_price: BigDecimal("500.50"), date_time: 2.days.from_now)
        top = create(:event, event_code: "TOP", ticket_price: Event::MAX_TICKET_PRICE, date_time: 3.days.from_now)

        get "/api/events/search", params: { min_price: "500.50" }
        expect(response).to have_http_status(:ok)
        expect(response.parsed_body.fetch("events").pluck("id")).to eq([ mid.id, top.id ])

        get "/api/events/search", params: { max_price: "500.50" }
        expect(response.parsed_body.fetch("events").pluck("id")).to eq([ free.id, mid.id ])

        get "/api/events/search", params: { min_price: "0.00", max_price: "99999999.99" }
        expect(response.parsed_body.fetch("events").pluck("id")).to eq([ free.id, mid.id, top.id ])
      end
    end

    it "rejects negative, malformed, >2-decimal, non-numeric, over-limit, and reversed price parameters with 422" do
      event = create(:event, seats_available: 42)

      [
        { min_price: "-0.01" },
        { max_price: "-10" },
        { min_price: "abc" },
        { max_price: "10.123" },
        { min_price: true },
        { max_price: false },
        { min_price: { amount: "100" } },
        { max_price: [ "100" ] },
        { max_price: "100000000.00" },
        { min_price: "500", max_price: "100" }
      ].each do |invalid_params|
        get "/api/events/search", params: invalid_params

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body["errors"]).to be_present
      end

      expect(event.reload.seats_available).to eq(42)
    end
  end

  describe "combined filters" do
    it "combines all five filter types with logical AND and returns empty when no event matches all" do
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
        expect(response.parsed_body).to eq(
          "events" => [
            {
              "id" => match.id,
              "event_code" => "MATCH1",
              "name" => "Summer Music Festival",
              "venue" => "Gurugram Kingdom of Dreams",
              "category" => "Concert",
              "date_time" => "2027-05-15T18:00:00Z",
              "ticket_price" => "1200.00",
              "seats_available" => 200
            }
          ]
        )

        get "/api/events/search", params: {
          name: "music",
          venue: "gurugram",
          category: "concert",
          start_date: "2027-01-01",
          end_date: "2027-06-30",
          min_price: "1300",
          max_price: "1500"
        }

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body).to eq("events" => [])
      end
    end
  end
end
