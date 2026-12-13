require "rails_helper"

RSpec.describe "PUT /api/events/:id", type: :request do
  let(:admin) { create(:user, role: "admin") }
  let(:user) { create(:user, role: "user") }
  let(:admin_headers) { { "Authorization" => "Bearer #{JsonWebToken.encode(admin)}" } }
  let(:user_headers) { { "Authorization" => "Bearer #{JsonWebToken.encode(user)}" } }
  let!(:event) do
    create(
      :event,
      event_code: "CONF2027",
      name: "Original Name",
      venue: "Original Venue",
      category: "Conference",
      ticket_price: BigDecimal("1000.00"),
      seats_available: 100
    )
  end

  describe "authorization" do
    it "returns 401 when unauthenticated" do
      put "/api/events/#{event.id}", params: { name: "Updated Name" }, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(response.parsed_body).to eq("error" => "Unauthorized")
      expect(event.reload.name).to eq("Original Name")
    end

    it "returns 403 for a non-admin user" do
      put "/api/events/#{event.id}", params: { name: "Updated Name" }, headers: user_headers, as: :json

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body).to eq("error" => "Forbidden")
      expect(event.reload.name).to eq("Original Name")
    end
  end

  describe "admin updates" do
    it "updates permitted attributes partially and returns 200" do
      put "/api/events/#{event.id}",
          params: { venue: "Mumbai Hall", ticket_price: "1250.50" },
          headers: admin_headers,
          as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq(
        "event" => {
          "id" => event.id,
          "event_code" => "CONF2027",
          "name" => "Original Name",
          "venue" => "Mumbai Hall",
          "category" => "Conference",
          "date_time" => event.date_time.utc.iso8601,
          "ticket_price" => "1250.50",
          "seats_available" => 100
        }
      )
      expect(event.reload.venue).to eq("Mumbai Hall")
      expect(event.ticket_price).to eq(BigDecimal("1250.50"))
    end

    it "accepts the maximum decimal(10, 2) ticket_price boundary" do
      put "/api/events/#{event.id}",
          params: { ticket_price: "99999999.99" },
          headers: admin_headers,
          as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("event", "ticket_price")).to eq("99999999.99")
      expect(event.reload.ticket_price).to eq(BigDecimal("99999999.99"))
    end

    it "ignores protected database-managed fields like id, created_at, and updated_at" do
      original_created_at = event.created_at

      put "/api/events/#{event.id}",
          params: {
            id: 999_999,
            created_at: "2000-01-01T00:00:00Z",
            updated_at: "2000-01-01T00:00:00Z",
            name: "Safe Name"
          },
          headers: admin_headers,
          as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("event", "id")).to eq(event.id)
      expect(event.reload.name).to eq("Safe Name")
      expect(event.created_at.to_i).to eq(original_created_at.to_i)
      expect(event.updated_at).to be > Time.utc(2020, 1, 1)
    end
  end

  describe "validation and not found handling" do
    it "rejects duplicate event_code without partially persisting other updated fields" do
      create(:event, event_code: "OTHER2027")

      put "/api/events/#{event.id}",
          params: { name: "Should Not Persist", event_code: "other2027" },
          headers: admin_headers,
          as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["errors"]).to be_present
      expect(event.reload.name).to eq("Original Name")
      expect(event.event_code).to eq("CONF2027")
    end

    it "rejects invalid partial updates without mutating the record" do
      original_date_time = event.date_time

      [
        { name: "Changed Name", ticket_price: "-5.00" },
        { name: "Changed Name", ticket_price: "100000000.00" },
        { name: "Changed Name", ticket_price: "abc" },
        { name: "Changed Name", ticket_price: true },
        { name: "Changed Name", ticket_price: { amount: "10.00" } },
        { name: "Changed Name", date_time: "not-a-date" },
        { name: "Changed Name", date_time: 12345 },
        { name: "Changed Name", seats_available: "50" },
        { name: "Changed Name", seats_available: 12.5 },
        { event_code: "CONF\x002027" },
        { name: "Music\x00Festival" },
        { venue: "Delhi\x00Hall" },
        { category: "Tech\x00" }
      ].each do |invalid_payload|
        put "/api/events/#{event.id}",
            params: invalid_payload,
            headers: admin_headers,
            as: :json

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body["errors"]).to be_present
        expect(event.reload.name).to eq("Original Name")
        expect(event.ticket_price).to eq(BigDecimal("1000.00"))
        expect(event.seats_available).to eq(100)
        expect(event.date_time.to_i).to eq(original_date_time.to_i)
      end
    end

    it "returns 404 when the event does not exist" do
      put "/api/events/999999",
          params: { name: "Missing" },
          headers: admin_headers,
          as: :json

      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body).to eq("error" => "Event not found")
    end
  end
end
