require "rails_helper"

RSpec.describe "POST /api/auth/register", type: :request do
  let(:valid_payload) do
    {
      email: "User@Example.com",
      password: "password123",
      password_confirmation: "password123"
    }
  end

  describe "valid registration" do
    it "creates a user with the default user role, hashes the password, and returns 201 without password fields" do
      expect {
        post "/api/auth/register", params: valid_payload, as: :json
      }.to change(User, :count).by(1)

      expect(response).to have_http_status(:created)
      expect(response.media_type).to eq("application/json")

      user = User.last
      expect(user.role).to eq("user")
      expect(user.password_digest).not_to eq("password123")
      expect(BCrypt::Password.new(user.password_digest)).to eq("password123")

      body = response.parsed_body
      expect(body).to eq(
        "user" => {
          "id" => user.id,
          "email" => "user@example.com",
          "role" => "user"
        }
      )
      expect(body["user"].keys).not_to include("password", "password_digest", "password_confirmation")
    end

    it "ignores attempts to assign an admin role during registration" do
      expect {
        post "/api/auth/register", params: valid_payload.merge(role: "admin"), as: :json
      }.to change(User, :count).by(1)

      expect(response).to have_http_status(:created)
      expect(User.last.role).to eq("user")
      expect(response.parsed_body.dig("user", "role")).to eq("user")
    end
  end

  describe "invalid registration" do
    it "rejects duplicate emails including case-insensitive matches" do
      create(:user, email: "user@example.com")

      expect {
        post "/api/auth/register", params: valid_payload.merge(email: "USER@EXAMPLE.COM"), as: :json
      }.not_to change(User, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["errors"]).to be_present
    end

    it "handles concurrent duplicate registration with 422 when the database unique index rejects the insert" do
      allow(User).to receive(:new).and_wrap_original do |original_new, *args|
        user = original_new.call(*args)
        allow(user).to receive(:_create_record).and_wrap_original do |original_create, *create_args|
          User.connection.execute(
            "INSERT INTO users (email, password_digest, role, created_at, updated_at) " \
            "VALUES ('user@example.com', #{User.connection.quote(user.password_digest)}, 'user', NOW(), NOW())"
          )
          original_create.call(*create_args)
        end
        user
      end

      expect {
        post "/api/auth/register", params: valid_payload.merge(email: "USER@EXAMPLE.COM"), as: :json
      }.not_to change(User, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.media_type).to eq("application/json")
      expect(response.parsed_body).to eq("errors" => [ "Email has already been taken" ])
    end

    it "rejects missing or invalid email" do
      expect {
        post "/api/auth/register", params: valid_payload.merge(email: "invalid-email"), as: :json
      }.not_to change(User, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["errors"]).to be_present

      expect {
        post "/api/auth/register", params: valid_payload.except(:email), as: :json
      }.not_to change(User, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["errors"]).to be_present
    end

    it "rejects missing or invalid password and confirmation mismatches" do
      [
        valid_payload.except(:password, :password_confirmation),
        valid_payload.except(:password_confirmation),
        valid_payload.merge(password: "short77", password_confirmation: "short77"),
        valid_payload.merge(password_confirmation: "different123")
      ].each do |invalid_payload|
        expect {
          post "/api/auth/register", params: invalid_payload, as: :json
        }.not_to change(User, :count)

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body["errors"]).to be_present
      end
    end

    it "rejects non-string credential types (integers, booleans, and nested objects) with 422" do
      [
        [ valid_payload.merge(email: 123), "Email must be a string" ],
        [ valid_payload.merge(email: true), "Email must be a string" ],
        [ valid_payload.merge(email: { value: "user@example.com" }), "Email must be a string" ],
        [ valid_payload.merge(password: 123, password_confirmation: 123), "Password must be a string" ],
        [ valid_payload.merge(password: true, password_confirmation: true), "Password must be a string" ],
        [ valid_payload.merge(password: { value: "password123" }), "Password must be a string" ],
        [ valid_payload.merge(password_confirmation: 123), "Password confirmation must be a string" ],
        [ valid_payload.merge(password_confirmation: false), "Password confirmation must be a string" ],
        [ valid_payload.merge(password_confirmation: { value: "password123" }), "Password confirmation must be a string" ]
      ].each do |malformed_payload, expected_message|
        expect {
          post "/api/auth/register", params: malformed_payload, as: :json
        }.not_to change(User, :count)

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.media_type).to eq("application/json")
        expect(response.parsed_body["errors"]).to include(expected_message)
      end
    end

    it "rejects null bytes at the start, middle, or end of credential strings with 422" do
      [
        [ valid_payload.merge(email: "\x00user@example.com"), "Email cannot contain null bytes" ],
        [ valid_payload.merge(email: "user\x00@example.com"), "Email cannot contain null bytes" ],
        [ valid_payload.merge(email: "user@example.com\x00"), "Email cannot contain null bytes" ],
        [ valid_payload.merge(password: "\x00password123", password_confirmation: "\x00password123"), "Password cannot contain null bytes" ],
        [ valid_payload.merge(password: "pass\x00word123", password_confirmation: "pass\x00word123"), "Password cannot contain null bytes" ],
        [ valid_payload.merge(password: "password123\x00", password_confirmation: "password123\x00"), "Password cannot contain null bytes" ],
        [ valid_payload.merge(password_confirmation: "\x00password123"), "Password confirmation cannot contain null bytes" ],
        [ valid_payload.merge(password_confirmation: "pass\x00word123"), "Password confirmation cannot contain null bytes" ],
        [ valid_payload.merge(password_confirmation: "password123\x00"), "Password confirmation cannot contain null bytes" ]
      ].each do |malformed_payload, expected_message|
        expect {
          post "/api/auth/register", params: malformed_payload, as: :json
        }.not_to change(User, :count)

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.media_type).to eq("application/json")
        expect(response.parsed_body["errors"]).to include(expected_message)
      end
    end
  end
end
