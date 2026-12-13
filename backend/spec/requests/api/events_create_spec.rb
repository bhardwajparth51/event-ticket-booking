require "rails_helper"

RSpec.describe "POST /api/events", type: :request do
  let(:admin) { create(:user, role: "admin") }
  let(:user) { create(:user, role: "user") }
  let(:admin_headers) { { "Authorization" => "Bearer #{JsonWebToken.encode(admin)}" } }
  let(:user_headers) { { "Authorization" => "Bearer #{JsonWebToken.encode(user)}" } }

  let(:valid_payload) do
    {
      event_code: "TECHCONF2027",
      name: "Technology Conference",
      venue: "Delhi Convention Centre",
      category: "Technology",
      date_time: "2027-05-15T10:00:00+05:30",
      ticket_price: "1500.00",
      seats_available: 200
    }
  end

  describe "authorization" do
    it "returns 401 when unauthenticated" do
      expect {
        post "/api/events", params: valid_payload, as: :json
      }.not_to change(Event, :count)

      expect(response).to have_http_status(:unauthorized)
      expect(response.parsed_body).to eq("error" => "Unauthorized")
    end

    it "returns 403 for a non-admin user" do
      expect {
        post "/api/events", params: valid_payload, headers: user_headers, as: :json
      }.not_to change(Event, :count)

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body).to eq("error" => "Forbidden")
    end
  end

  describe "admin creation" do
    it "creates an event and returns 201 with only the documented event attributes" do
      expect {
        post "/api/events", params: valid_payload, headers: admin_headers, as: :json
      }.to change(Event, :count).by(1)

      expect(response).to have_http_status(:created)
      expect(response.media_type).to eq("application/json")

      event = Event.last
      expect(response.parsed_body).to eq(
        "event" => {
          "id" => event.id,
          "event_code" => "TECHCONF2027",
          "name" => "Technology Conference",
          "venue" => "Delhi Convention Centre",
          "category" => "Technology",
          "date_time" => "2027-05-15T04:30:00Z",
          "ticket_price" => "1500.00",
          "seats_available" => 200
        }
      )
      expect(response.parsed_body["event"].keys).not_to include("created_at", "updated_at")
    end
  end

  describe "validation and input rejection" do
    it "rejects duplicate event codes including case-insensitive matches" do
      create(:event, event_code: "TECHCONF2027")

      expect {
        post "/api/events", params: valid_payload.merge(event_code: "techconf2027"), headers: admin_headers, as: :json
      }.not_to change(Event, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["errors"]).to be_present
    end

    it "handles concurrent duplicate event_code database uniqueness errors with 422" do
      allow(Event).to receive(:new).and_wrap_original do |original_new, *args|
        event = original_new.call(*args)
        allow(event).to receive(:_create_record).and_wrap_original do |original_create, *create_args|
          Event.connection.execute(
            "INSERT INTO events (event_code, name, venue, category, date_time, ticket_price, seats_available, created_at, updated_at) " \
            "VALUES ('TECHCONF2027', 'Race', 'Venue', 'Tech', NOW() + INTERVAL '1 day', 100.00, 10, NOW(), NOW())"
          )
          original_create.call(*create_args)
        end
        event
      end

      expect {
        post "/api/events", params: valid_payload, headers: admin_headers, as: :json
      }.not_to change(Event, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body).to eq("errors" => [ "Event code has already been taken" ])
    end

    it "rejects missing required fields, blank event_code, negative price, invalid price types, invalid seats, and invalid date_time" do
      [
        valid_payload.except(:event_code),
        valid_payload.except(:name),
        valid_payload.merge(event_code: "   "),
        valid_payload.merge(ticket_price: "-10.00"),
        valid_payload.merge(ticket_price: "100000000.00"),
        valid_payload.merge(ticket_price: "abc"),
        valid_payload.merge(ticket_price: true),
        valid_payload.merge(ticket_price: { amount: "10.00" }),
        valid_payload.merge(seats_available: -1),
        valid_payload.merge(seats_available: "200"),
        valid_payload.merge(seats_available: 12.5),
        valid_payload.merge(seats_available: true),
        valid_payload.merge(date_time: "not-a-date"),
        valid_payload.merge(date_time: 12345),
        valid_payload.merge(event_code: "TECH\x00CONF"),
        valid_payload.merge(name: "Concert\x00"),
        valid_payload.merge(venue: "Delhi\x00Hall"),
        valid_payload.merge(category: "Music\x00")
      ].each do |invalid_payload|
        expect {
          post "/api/events", params: invalid_payload, headers: admin_headers, as: :json
        }.not_to change(Event, :count)

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body["errors"]).to be_present
      end
    end
  end
end
