require "rails_helper"

RSpec.describe "DELETE /api/events/:id", type: :request do
  let(:admin) { create(:user, role: "admin") }
  let(:user) { create(:user, role: "user") }
  let(:admin_headers) { { "Authorization" => "Bearer #{JsonWebToken.encode(admin)}" } }
  let(:user_headers) { { "Authorization" => "Bearer #{JsonWebToken.encode(user)}" } }
  let!(:event) { create(:event) }

  describe "authorization" do
    it "returns 401 when unauthenticated" do
      expect {
        delete "/api/events/#{event.id}"
      }.not_to change(Event, :count)

      expect(response).to have_http_status(:unauthorized)
      expect(response.parsed_body).to eq("error" => "Unauthorized")
    end

    it "returns 403 for a non-admin user" do
      expect {
        delete "/api/events/#{event.id}", headers: user_headers
      }.not_to change(Event, :count)

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body).to eq("error" => "Forbidden")
    end
  end

  describe "admin deletion" do
    it "deletes the event and returns 204 No Content" do
      expect {
        delete "/api/events/#{event.id}", headers: admin_headers
      }.to change(Event, :count).by(-1)

      expect(response).to have_http_status(:no_content)
      expect(response.body).to be_empty
      expect(Event.find_by(id: event.id)).to be_nil
    end

    it "returns 404 when the event does not exist" do
      delete "/api/events/999999", headers: admin_headers

      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body).to eq("error" => "Event not found")
    end

    it "returns 422 and preserves the event and booking when bookings exist" do
      booking = create(:booking, event: event)

      expect {
        delete "/api/events/#{event.id}", headers: admin_headers
      }.not_to change(Event, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["errors"]).to be_present
      expect(Booking.exists?(booking.id)).to be(true)
    end
  end
end
