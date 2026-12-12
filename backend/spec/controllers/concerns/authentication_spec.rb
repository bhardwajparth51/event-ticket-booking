require "rails_helper"

RSpec.describe Authentication, type: :controller do
  let(:user) { create(:user) }
  let(:admin) { create(:user, role: "admin") }

  describe "authentication" do
    controller(ApplicationController) do
      before_action :authenticate_user!

      def index
        render json: { user_id: current_user.id }, status: :ok
      end
    end

    it "authenticates a valid bearer token (case-insensitive scheme) and exposes current_user" do
      token = JsonWebToken.encode(user)

      [ "Bearer #{token}", "bearer #{token}" ].each do |header|
        request.headers["Authorization"] = header

        get :index

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body).to eq("user_id" => user.id)
        expect(controller.current_user).to eq(user)
      end
    end

    it "rejects requests without an Authorization header with 401" do
      get :index

      expect(response).to have_http_status(:unauthorized)
      expect(response.parsed_body).to eq("error" => "Unauthorized")
    end

    it "rejects malformed Authorization headers with 401" do
      token = JsonWebToken.encode(user)

      [
        "Token #{token}",
        "Bearer",
        "Bearer   ",
        "Bearer #{token} extra"
      ].each do |header|
        request.headers["Authorization"] = header

        get :index

        expect(response).to have_http_status(:unauthorized)
        expect(response.parsed_body).to eq("error" => "Unauthorized")
      end
    end

    it "rejects Authorization headers containing invalid UTF-8 or non-ASCII bytes with 401" do
      [
        "Bearer a\xFF.b.c",
        "Bearer a\xFF.b.c".b,
        "a\xFF"
      ].each do |header|
        request.headers["Authorization"] = header

        get :index

        expect(response).to have_http_status(:unauthorized)
        expect(response.parsed_body).to eq("error" => "Unauthorized")
      end
    end

    it "rejects invalid, expired, and wrong-secret JWTs with 401" do
      expired_token = JWT.encode(
        { sub: user.id, iat: 25.hours.ago.to_i, exp: 1.hour.ago.to_i },
        Rails.application.secret_key_base,
        "HS256"
      )
      wrong_secret_token = JWT.encode(
        { sub: user.id, iat: Time.current.to_i, exp: 1.hour.from_now.to_i },
        "a_different_secret_key_at_least_32_bytes_long",
        "HS256"
      )

      [ "not.a.jwt", expired_token, wrong_secret_token ].each do |bad_token|
        request.headers["Authorization"] = "Bearer #{bad_token}"

        get :index

        expect(response).to have_http_status(:unauthorized)
        expect(response.parsed_body).to eq("error" => "Unauthorized")
      end
    end

    it "rejects a valid JWT referencing a deleted user with 401" do
      token = JsonWebToken.encode(user)
      user.destroy!
      request.headers["Authorization"] = "Bearer #{token}"

      get :index

      expect(response).to have_http_status(:unauthorized)
      expect(response.parsed_body).to eq("error" => "Unauthorized")
    end
  end

  describe "authorization" do
    controller(ApplicationController) do
      before_action :require_admin!

      def index
        render json: { status: "admin_ok" }, status: :ok
      end
    end

    it "allows an authenticated admin user" do
      request.headers["Authorization"] = "Bearer #{JsonWebToken.encode(admin)}"

      get :index

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq("status" => "admin_ok")
    end

    it "rejects an authenticated regular user with 403" do
      request.headers["Authorization"] = "Bearer #{JsonWebToken.encode(user)}"

      get :index

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body).to eq("error" => "Forbidden")
    end

    it "rejects an unauthenticated request with 401 rather than 403" do
      get :index

      expect(response).to have_http_status(:unauthorized)
      expect(response.parsed_body).to eq("error" => "Unauthorized")
    end
  end

  describe "current_user memoization and unauthenticated behavior" do
    controller(ApplicationController) do
      def index
        render json: {
          first_id: current_user&.id,
          second_id: current_user&.id
        }, status: :ok
      end
    end

    it "returns nil when unauthenticated without re-decoding on repeated calls" do
      expect(JsonWebToken).not_to receive(:decode)

      get :index

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq("first_id" => nil, "second_id" => nil)
      expect(controller.current_user).to be_nil
    end

    it "decodes the token and queries the user only once per request" do
      token = JsonWebToken.encode(user)
      request.headers["Authorization"] = "Bearer #{token}"

      expect(JsonWebToken).to receive(:decode).with(token).once.and_call_original
      expect(User).to receive(:find_by).with(id: user.id).once.and_call_original

      get :index

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq("first_id" => user.id, "second_id" => user.id)
    end
  end
end
