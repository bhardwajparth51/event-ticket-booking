require "rails_helper"

RSpec.describe "POST /api/events/:id/add-seats", type: :request do
  let(:admin) { create(:user, role: "admin") }
  let(:user) { create(:user, role: "user") }
  let(:admin_headers) { { "Authorization" => "Bearer #{JsonWebToken.encode(admin)}" } }
  let(:user_headers) { { "Authorization" => "Bearer #{JsonWebToken.encode(user)}" } }
  let!(:event) { create(:event, seats_available: 100) }

  describe "authorization" do
    it "returns 401 when unauthenticated" do
      post "/api/events/#{event.id}/add-seats", params: { seats: 50 }, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(response.parsed_body).to eq("error" => "Unauthorized")
      expect(event.reload.seats_available).to eq(100)
    end

    it "returns 403 for a non-admin user" do
      post "/api/events/#{event.id}/add-seats", params: { seats: 50 }, headers: user_headers, as: :json

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body).to eq("error" => "Forbidden")
      expect(event.reload.seats_available).to eq(100)
    end
  end

  describe "adding seats" do
    it "atomically increments seats_available and returns the updated event" do
      post "/api/events/#{event.id}/add-seats", params: { seats: 50 }, headers: admin_headers, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("application/json")
      expect(response.parsed_body).to eq(
        "event" => {
          "id" => event.id,
          "event_code" => event.event_code,
          "name" => event.name,
          "venue" => event.venue,
          "category" => event.category,
          "date_time" => event.date_time.utc.iso8601,
          "ticket_price" => format("%.2f", event.ticket_price),
          "seats_available" => 150
        }
      )
      expect(event.reload.seats_available).to eq(150)
    end
  end

  describe "validation, overflow, and not found handling" do
    it "rejects zero, negative, float, string, boolean, null, nested object, and missing seats" do
      [
        { seats: 0 },
        { seats: -10 },
        { seats: 12.5 },
        { seats: "50" },
        { seats: true },
        { seats: false },
        { seats: nil },
        { seats: { count: 50 } },
        {}
      ].each do |invalid_payload|
        post "/api/events/#{event.id}/add-seats", params: invalid_payload, headers: admin_headers, as: :json

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body["errors"]).to be_present
        expect(event.reload.seats_available).to eq(100)
      end
    end

    it "rejects seat additions that would overflow the integer column limit" do
      event.update!(seats_available: Event::MAX_SEATS - 5)

      post "/api/events/#{event.id}/add-seats", params: { seats: 10 }, headers: admin_headers, as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["errors"]).to be_present
      expect(event.reload.seats_available).to eq(Event::MAX_SEATS - 5)
    end

    it "returns 404 when the event does not exist" do
      post "/api/events/999999/add-seats", params: { seats: 50 }, headers: admin_headers, as: :json

      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body).to eq("error" => "Event not found")
    end
  end
end
