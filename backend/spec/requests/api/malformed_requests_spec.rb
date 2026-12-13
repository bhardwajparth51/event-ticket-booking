require "rails_helper"

RSpec.describe "Malformed request handling", type: :request do
  describe "malformed JSON request bodies" do
    it "returns 400 JSON without stack traces when Accept is application/json" do
      post "/api/auth/login",
           params: "{invalid-json",
           headers: { "Content-Type" => "application/json", "Accept" => "application/json" }

      expect(response).to have_http_status(:bad_request)
      expect(response.media_type).to eq("application/json")
      expect(response.parsed_body).to eq("error" => "Malformed request")
      expect(response.body).not_to include("exception", "traces", "ParseError")
    end

    it "returns 400 JSON instead of an HTML error page or template crash when Accept is omitted" do
      post "/api/auth/login",
           params: "{invalid-json",
           headers: { "Content-Type" => "application/json" }

      expect(response).to have_http_status(:bad_request)
      expect(response.media_type).to eq("application/json")
      expect(response.parsed_body).to eq("error" => "Malformed request")
    end

    it "returns 400 JSON when consider_all_requests_local is false (production setting)" do
      env_config = Rails.application.env_config
      original_local = Rails.application.config.consider_all_requests_local
      original_env_local = env_config["action_dispatch.show_detailed_exceptions"]

      Rails.application.config.consider_all_requests_local = false
      env_config["action_dispatch.show_detailed_exceptions"] = false

      post "/api/auth/login",
           params: "{invalid-json",
           headers: { "Content-Type" => "application/json" }

      expect(response).to have_http_status(:bad_request)
      expect(response.media_type).to eq("application/json")
      expect(response.parsed_body).to eq("error" => "Malformed request")
    ensure
      Rails.application.config.consider_all_requests_local = original_local
      env_config["action_dispatch.show_detailed_exceptions"] = original_env_local
    end
  end

  describe "invalid UTF-8 query parameters" do
    it "returns 400 JSON without internal exception details" do
      [ "/api/events/search?name=%FF", "/api/events/search?venue=delhi%C3%28" ].each do |path|
        get path, headers: { "Accept" => "application/json" }

        expect(response).to have_http_status(:bad_request)
        expect(response.media_type).to eq("application/json")
        expect(response.parsed_body).to eq("error" => "Malformed request")
        expect(response.body).not_to include("exception", "traces", "BadRequest")
      end
    end
  end

  describe "valid requests and unrelated exceptions" do
    it "leaves valid JSON requests unaffected and does not turn unexpected server errors into 400" do
      user = create(:user, email: "valid@example.com", password: "password123")

      post "/api/auth/login",
           params: { email: user.email, password: "password123" }.to_json,
           headers: { "Content-Type" => "application/json" }
      expect(response).to have_http_status(:ok)

      allow(Event).to receive(:upcoming).and_raise(RuntimeError, "unexpected failure")
      expect { get "/api/events" }.to raise_error(RuntimeError, "unexpected failure")
    end
  end
end
