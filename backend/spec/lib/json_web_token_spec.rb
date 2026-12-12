require "rails_helper"

RSpec.describe JsonWebToken do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user) }
  let(:secret_key) { Rails.application.secret_key_base }

  describe ".encode and .decode" do
    it "encodes a valid token with sub, iat, and 24-hour exp claims and decodes it" do
      freeze_time do
        token = described_class.encode(user)
        expect(token).to be_a(String)

        payload = described_class.decode(token)
        expect(payload).not_to be_nil
        expect(payload[:sub]).to eq(user.id)
        expect(payload[:iat]).to eq(Time.current.to_i)
        expect(payload[:exp]).to eq(24.hours.from_now.to_i)
      end
    end
  end

  describe ".decode rejection cases" do
    it "rejects an expired token" do
      token = nil
      travel_to 25.hours.ago do
        token = described_class.encode(user)
      end

      expect(described_class.decode(token)).to be_nil
    end

    it "rejects malformed or blank tokens" do
      expect(described_class.decode("not.a.valid.jwt")).to be_nil
      expect(described_class.decode("")).to be_nil
      expect(described_class.decode(nil)).to be_nil
    end

    it "rejects tokens with invalid UTF-8 or non-ASCII encodings without raising" do
      expect(described_class.decode("a\xFF.b.c")).to be_nil
      expect(described_class.decode("a\xFF.b.c".b)).to be_nil
      expect(described_class.decode("a.b.c".encode("UTF-16BE"))).to be_nil
    end

    it "rejects a token signed with an incorrect secret" do
      wrong_secret = "a_different_secret_key_at_least_32_bytes_long"
      token = JWT.encode(
        { sub: user.id, iat: Time.current.to_i, exp: 1.hour.from_now.to_i },
        wrong_secret,
        "HS256"
      )

      expect(described_class.decode(token)).to be_nil
    end

    it "rejects tokens using an unexpected signing algorithm" do
      unsigned_token = JWT.encode(
        { sub: user.id, iat: Time.current.to_i, exp: 1.hour.from_now.to_i },
        nil,
        "none"
      )
      hs512_token = JWT.encode(
        { sub: user.id, iat: Time.current.to_i, exp: 1.hour.from_now.to_i },
        secret_key,
        "HS512"
      )

      expect(described_class.decode(unsigned_token)).to be_nil
      expect(described_class.decode(hs512_token)).to be_nil
    end

    it "rejects tokens with missing or invalid required claims" do
      missing_sub = JWT.encode(
        { iat: Time.current.to_i, exp: 1.hour.from_now.to_i },
        secret_key,
        "HS256"
      )
      missing_exp = JWT.encode(
        { sub: user.id, iat: Time.current.to_i },
        secret_key,
        "HS256"
      )
      invalid_sub = JWT.encode(
        { sub: "not-an-id", iat: Time.current.to_i, exp: 1.hour.from_now.to_i },
        secret_key,
        "HS256"
      )

      expect(described_class.decode(missing_sub)).to be_nil
      expect(described_class.decode(missing_exp)).to be_nil
      expect(described_class.decode(invalid_sub)).to be_nil
    end
  end
end
