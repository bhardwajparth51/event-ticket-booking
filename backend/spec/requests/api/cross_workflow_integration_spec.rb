require "rails_helper"

RSpec.describe "End-to-end backend workflows", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  it "enforces auth, event management, booking lifecycle, price snapshots, isolation, deletion protection, and event start boundaries" do
    admin = create(:user, role: "admin")
    admin_headers = {
      "Authorization" => "Bearer #{JsonWebToken.encode(admin)}",
      "Content-Type" => "application/json"
    }

    # 1. User registration and login return a valid JWT
    post "/api/auth/register",
      params: {
        email: "Alice@Example.com",
        password: "password123",
        password_confirmation: "password123"
      }.to_json,
      headers: { "Content-Type" => "application/json" }
    expect(response).to have_http_status(:created)

    post "/api/auth/login",
      params: { email: "alice@example.com", password: "password123" }.to_json,
      headers: { "Content-Type" => "application/json" }
    expect(response).to have_http_status(:ok)

    alice_token = response.parsed_body.fetch("token")
    expect(JsonWebToken.decode(alice_token)["sub"]).to eq(User.find_by!(email: "alice@example.com").id)
    alice_headers = {
      "Authorization" => "Bearer #{alice_token}",
      "Content-Type" => "application/json"
    }

    post "/api/auth/register",
      params: {
        email: "bob@example.com",
        password: "password123",
        password_confirmation: "password123"
      }.to_json,
      headers: { "Content-Type" => "application/json" }
    expect(response).to have_http_status(:created)

    post "/api/auth/login",
      params: { email: "bob@example.com", password: "password123" }.to_json,
      headers: { "Content-Type" => "application/json" }
    bob_headers = {
      "Authorization" => "Bearer #{response.parsed_body.fetch("token")}",
      "Content-Type" => "application/json"
    }

    event_time = 2.hours.from_now.change(usec: 0)

    # 2. Admin creates an event
    post "/api/events",
      params: {
        event_code: "AUDITCONF2027",
        name: "Backend Audit Conf",
        venue: "Bengaluru Hall",
        category: "Technology",
        date_time: event_time.utc.iso8601,
        ticket_price: "1000.00",
        seats_available: 10
      }.to_json,
      headers: admin_headers
    expect(response).to have_http_status(:created)
    event_id = response.parsed_body.dig("event", "id")

    # 3. Normal user cannot create or modify events
    post "/api/events",
      params: {
        event_code: "NOPE2027",
        name: "Unauthorized Event",
        venue: "Nowhere",
        category: "Music",
        date_time: event_time.utc.iso8601,
        ticket_price: "500.00",
        seats_available: 10
      }.to_json,
      headers: alice_headers
    expect(response).to have_http_status(:forbidden)

    put "/api/events/#{event_id}",
      params: { ticket_price: "1.00" }.to_json,
      headers: alice_headers
    expect(response).to have_http_status(:forbidden)

    post "/api/events/#{event_id}/add-seats",
      params: { seats: 5 }.to_json,
      headers: alice_headers
    expect(response).to have_http_status(:forbidden)

    delete "/api/events/#{event_id}", headers: alice_headers
    expect(response).to have_http_status(:forbidden)

    # Public search & listing locate the newly created upcoming event
    get "/api/events/search", params: { name: "audit", venue: "bengaluru", category: "technology" }
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.fetch("events").map { |e| e["id"] }).to eq([ event_id ])

    # 4 & 5. User books tickets successfully and available seats decrease
    post "/api/events/#{event_id}/book",
      params: { tickets: 3 }.to_json,
      headers: alice_headers
    expect(response).to have_http_status(:created)
    booking_id = response.parsed_body.dig("booking", "id")
    expect(response.parsed_body["booking"]).to include(
      "event_id" => event_id,
      "tickets" => 3,
      "ticket_price" => "1000.00",
      "total_price" => "3000.00",
      "status" => "confirmed"
    )
    expect(Event.find(event_id).seats_available).to eq(7)

    # 6. User sees the booking in booking history
    get "/api/bookings/me", headers: { "Authorization" => alice_headers["Authorization"] }
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body["bookings"].length).to eq(1)
    expect(response.parsed_body["bookings"].first).to include(
      "id" => booking_id,
      "ticket_price" => "1000.00",
      "total_price" => "3000.00",
      "status" => "confirmed"
    )

    # 7. Event price changes, but historical booking prices remain unchanged
    put "/api/events/#{event_id}",
      params: { ticket_price: "2500.00" }.to_json,
      headers: admin_headers
    expect(response).to have_http_status(:ok)

    get "/api/bookings/me", headers: { "Authorization" => alice_headers["Authorization"] }
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body["bookings"].first).to include(
      "ticket_price" => "1000.00",
      "total_price" => "3000.00"
    )

    # 12. Another user cannot access or cancel someone else's booking
    get "/api/bookings/me", headers: { "Authorization" => bob_headers["Authorization"] }
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to eq("bookings" => [])

    post "/api/bookings/#{booking_id}/cancel", headers: bob_headers
    expect(response).to have_http_status(:not_found)
    expect(Booking.find(booking_id).status).to eq("confirmed")
    expect(Event.find(event_id).seats_available).to eq(7)

    # 8 & 9. User cancels before event starts and seats are restored exactly once
    post "/api/bookings/#{booking_id}/cancel", headers: alice_headers
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.dig("booking", "status")).to eq("cancelled")
    expect(Event.find(event_id).seats_available).to eq(10)

    post "/api/bookings/#{booking_id}/cancel", headers: alice_headers
    expect(response).to have_http_status(:unprocessable_content)
    expect(Event.find(event_id).seats_available).to eq(10)

    # 10. Booking history shows the cancelled status and preserves snapshot prices
    get "/api/bookings/me", headers: { "Authorization" => alice_headers["Authorization"] }
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body["bookings"].first).to include(
      "id" => booking_id,
      "ticket_price" => "1000.00",
      "total_price" => "3000.00",
      "status" => "cancelled"
    )

    # 11. Event cannot be deleted while bookings exist (even cancelled ones)
    delete "/api/events/#{event_id}", headers: admin_headers
    expect(response).to have_http_status(:unprocessable_content)
    expect(Event.exists?(event_id)).to be(true)

    # Create another confirmed booking before the event starts to test post-start boundaries
    post "/api/events/#{event_id}/book",
      params: { tickets: 2 }.to_json,
      headers: alice_headers
    expect(response).to have_http_status(:created)
    active_booking_id = response.parsed_body.dig("booking", "id")

    # 13. Neither booking nor cancellation is allowed after the event starts
    travel_to(event_time + 1.minute) do
      post "/api/events/#{event_id}/book",
        params: { tickets: 1 }.to_json,
        headers: bob_headers
      expect(response).to have_http_status(:unprocessable_content)

      post "/api/bookings/#{active_booking_id}/cancel", headers: alice_headers
      expect(response).to have_http_status(:unprocessable_content)
      expect(Booking.find(active_booking_id).status).to eq("confirmed")
      expect(Event.find(event_id).seats_available).to eq(8)
    end
  end
end
