require "rails_helper"

RSpec.describe "GET /api/bookings/me", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user) }
  let(:other_user) { create(:user) }
  let(:user_headers) { { "Authorization" => "Bearer #{JsonWebToken.encode(user)}" } }

  describe "authentication" do
    it "returns 401 when unauthenticated" do
      get "/api/bookings/me"

      expect(response).to have_http_status(:unauthorized)
      expect(response.parsed_body).to eq("error" => "Unauthorized")
    end
  end

  describe "booking history" do
    it "returns an empty array when the user has no bookings" do
      create(:booking, user: other_user)

      get "/api/bookings/me", headers: user_headers

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("application/json")
      expect(response.parsed_body).to eq("bookings" => [])
    end

    it "returns only the current user's bookings (ignoring user_id params), newest first with deterministic tie-breaking" do
      freeze_time do
        event_one = create(
          :event,
          name: "Technology Conference",
          venue: "New Delhi",
          category: "Technology",
          date_time: Time.utc(2027, 5, 1, 10, 0, 0),
          ticket_price: BigDecimal("1500.50")
        )
        event_two = create(
          :event,
          name: "Jazz Night",
          venue: "Mumbai Club",
          category: "Concert",
          date_time: Time.utc(2027, 6, 10, 19, 30, 0),
          ticket_price: BigDecimal("900.00")
        )

        older = create(
          :booking,
          user: user,
          event: event_one,
          tickets: 2,
          ticket_price: BigDecimal("1500.50"),
          total_price: BigDecimal("3001.00"),
          booked_at: 2.days.ago,
          status: "confirmed"
        )
        same_time = 1.day.ago
        tie_first = create(
          :booking,
          user: user,
          event: event_two,
          tickets: 1,
          ticket_price: BigDecimal("900.00"),
          total_price: BigDecimal("900.00"),
          booked_at: same_time,
          status: "cancelled"
        )
        tie_second = create(
          :booking,
          user: user,
          event: event_two,
          tickets: 3,
          ticket_price: BigDecimal("900.00"),
          total_price: BigDecimal("2700.00"),
          booked_at: same_time,
          status: "confirmed"
        )
        create(:booking, user: other_user, event: event_one, booked_at: Time.current)

        # Mutate current event prices after booking to prove snapshots are preserved.
        event_one.update!(ticket_price: BigDecimal("2500.00"))
        event_two.update!(ticket_price: BigDecimal("1800.00"))

        get "/api/bookings/me", params: { user_id: other_user.id }, headers: user_headers

        expect(response).to have_http_status(:ok)
        expect(response.media_type).to eq("application/json")
        expect(response.parsed_body).to eq(
          "bookings" => [
            {
              "id" => tie_second.id,
              "event_id" => event_two.id,
              "event_name" => "Jazz Night",
              "event_venue" => "Mumbai Club",
              "event_category" => "Concert",
              "event_date_time" => "2027-06-10T19:30:00Z",
              "tickets" => 3,
              "ticket_price" => "900.00",
              "total_price" => "2700.00",
              "booked_at" => same_time.utc.iso8601,
              "status" => "confirmed"
            },
            {
              "id" => tie_first.id,
              "event_id" => event_two.id,
              "event_name" => "Jazz Night",
              "event_venue" => "Mumbai Club",
              "event_category" => "Concert",
              "event_date_time" => "2027-06-10T19:30:00Z",
              "tickets" => 1,
              "ticket_price" => "900.00",
              "total_price" => "900.00",
              "booked_at" => same_time.utc.iso8601,
              "status" => "cancelled"
            },
            {
              "id" => older.id,
              "event_id" => event_one.id,
              "event_name" => "Technology Conference",
              "event_venue" => "New Delhi",
              "event_category" => "Technology",
              "event_date_time" => "2027-05-01T10:00:00Z",
              "tickets" => 2,
              "ticket_price" => "1500.50",
              "total_price" => "3001.00",
              "booked_at" => 2.days.ago.utc.iso8601,
              "status" => "confirmed"
            }
          ]
        )

        response.parsed_body.fetch("bookings").each do |entry|
          expect(entry.keys).not_to include("user_id", "password_digest")
        end
        expect(older.reload.ticket_price).to eq(BigDecimal("1500.50"))
      end
    end
  end
end
