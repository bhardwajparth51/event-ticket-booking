require "rails_helper"

RSpec.describe "POST /api/auth/login", type: :request do
  let!(:user) { create(:user, email: "user@example.com", password: "password123") }

  describe "valid credentials" do
    it "authenticates the user, returns 200 with a valid JWT and public user fields, and omits password fields" do
      post "/api/auth/login", params: { email: "user@example.com", password: "password123" }, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("application/json")

      body = response.parsed_body
      expect(body["token"]).to be_present
      expect(body["user"]).to eq(
        "id" => user.id,
        "email" => "user@example.com",
        "role" => "user"
      )
      expect(body["user"].keys).not_to include("password", "password_digest")

      decoded = JsonWebToken.decode(body["token"])
      expect(decoded).not_to be_nil
      expect(decoded[:sub]).to eq(user.id)
    end

    it "normalizes email consistently with registration" do
      post "/api/auth/login", params: { email: "  USER@EXAMPLE.COM  ", password: "password123" }, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig("user", "email")).to eq("user@example.com")
    end
  end

  describe "invalid credentials" do
    it "returns the same generic 401 error for incorrect password, unknown email, and missing credentials" do
      expected_error = { "error" => "Invalid email or password" }

      [
        { email: "user@example.com", password: "wrong-password" },
        { email: "unknown@example.com", password: "password123" },
        { email: "user@example.com" },
        {}
      ].each do |payload|
        post "/api/auth/login", params: payload, as: :json

        expect(response).to have_http_status(:unauthorized)
        expect(response.media_type).to eq("application/json")
        expect(response.parsed_body).to eq(expected_error)
        expect(response.parsed_body).not_to have_key("token")
      end
    end

    it "returns the same generic 401 error for non-string credential types" do
      expected_error = { "error" => "Invalid email or password" }

      [
        { email: 123, password: "password123" },
        { email: true, password: "password123" },
        { email: { value: "user@example.com" }, password: "password123" },
        { email: "user@example.com", password: 123 },
        { email: "user@example.com", password: true },
        { email: "user@example.com", password: { value: "password123" } }
      ].each do |malformed_payload|
        post "/api/auth/login", params: malformed_payload, as: :json

        expect(response).to have_http_status(:unauthorized)
        expect(response.media_type).to eq("application/json")
        expect(response.parsed_body).to eq(expected_error)
        expect(response.parsed_body).not_to have_key("token")
      end
    end

    it "returns the same generic 401 error for null bytes at start, middle, or end of email and password" do
      expected_error = { "error" => "Invalid email or password" }

      [
        { email: "\x00user@example.com", password: "password123" },
        { email: "user\x00@example.com", password: "password123" },
        { email: "user@example.com\x00", password: "password123" },
        { email: "user@example.com", password: "\x00password123" },
        { email: "user@example.com", password: "pass\x00word123" },
        { email: "user@example.com", password: "password123\x00" },
        { email: "unknown\x00@example.com", password: "password123" }
      ].each do |malformed_payload|
        post "/api/auth/login", params: malformed_payload, as: :json

        expect(response).to have_http_status(:unauthorized)
        expect(response.media_type).to eq("application/json")
        expect(response.parsed_body).to eq(expected_error)
        expect(response.parsed_body).not_to have_key("token")
      end
    end
  end
end
