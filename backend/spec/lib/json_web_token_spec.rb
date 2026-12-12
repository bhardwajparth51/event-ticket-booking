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

    it "rejects encoding for nil, non-User, unsaved, destroyed, or invalid users" do
      unsaved_user = build(:user)
      unsaved_with_id = build(:user, id: 999)
      destroyed_user = create(:user).tap(&:destroy!)
      invalid_user = create(:user).tap { |record| record.email = "not-an-email" }

      [ nil, "not-a-user", unsaved_user, unsaved_with_id, destroyed_user, invalid_user ].each do |bad_user|
        expect { described_class.encode(bad_user) }.to raise_error(ArgumentError)
      end
    end
  end

  describe ".decode rejection cases" do
    it "rejects an expired token including at the exact 24-hour boundary" do
      expired_token = nil
      boundary_token = nil

      travel_to 25.hours.ago do
        expired_token = described_class.encode(user)
      end

      freeze_time do
        boundary_token = described_class.encode(user)
        travel 24.hours
        expect(described_class.decode(boundary_token)).to be_nil
      end

      expect(described_class.decode(expired_token)).to be_nil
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
      now = Time.current.to_i
      future_exp = 1.hour.from_now.to_i

      invalid_payloads = [
        { iat: now, exp: future_exp },
        { sub: user.id, exp: future_exp },
        { sub: user.id, iat: now },
        { sub: "not-an-id", iat: now, exp: future_exp },
        { sub: 0, iat: now, exp: future_exp },
        { sub: -1, iat: now, exp: future_exp },
        { sub: 1.5, iat: now, exp: future_exp },
        { sub: user.id, iat: 0, exp: future_exp },
        { sub: user.id, iat: -5, exp: future_exp },
        { sub: user.id, iat: now + 0.5, exp: future_exp },
        { sub: user.id, iat: 1.minute.from_now.to_i, exp: future_exp },
        { sub: user.id, iat: now, exp: 0 },
        { sub: user.id, iat: now, exp: -10 },
        { sub: user.id, iat: now, exp: future_exp + 0.5 },
        { sub: user.id, iat: now, exp: "never" }
      ]

      invalid_payloads.each do |payload|
        token = sign_raw_token(payload, secret_key)
        expect(described_class.decode(token)).to be_nil, "Expected payload #{payload.inspect} to be rejected"
      end
    end
  end

  describe "signing secret configuration" do
    around do |example|
      original_jwt_secret = ENV["JWT_SECRET"]
      original_present = ENV.key?("JWT_SECRET")
      example.run
    ensure
      if original_present
        ENV["JWT_SECRET"] = original_jwt_secret
      else
        ENV.delete("JWT_SECRET")
      end
    end

    it "uses JWT_SECRET when configured and rejects tokens signed with secret_key_base" do
      ENV["JWT_SECRET"] = "custom_jwt_secret_with_at_least_32_bytes"
      token = described_class.encode(user)
      fallback_token = JWT.encode(
        { sub: user.id, iat: Time.current.to_i, exp: 1.hour.from_now.to_i },
        secret_key,
        "HS256"
      )

      expect(described_class.decode(token)[:sub]).to eq(user.id)
      expect(described_class.decode(fallback_token)).to be_nil
    end

    it "falls back to secret_key_base in local environments when JWT_SECRET is unset" do
      ENV.delete("JWT_SECRET")
      token = described_class.encode(user)

      payload, = JWT.decode(token, secret_key, true, { algorithm: "HS256" })
      expect(payload["sub"]).to eq(user.id)
    end

    it "requires JWT_SECRET in non-local environments" do
      ENV.delete("JWT_SECRET")
      allow(Rails.env).to receive(:local?).and_return(false)

      expect { described_class.encode(user) }.to raise_error(KeyError)
      expect { described_class.decode("header.payload.sig") }.to raise_error(KeyError)
    end

    it "rejects empty or short signing secrets (< 32 bytes)" do
      [ "", "too-short-secret" ].each do |weak_secret|
        ENV["JWT_SECRET"] = weak_secret

        expect { described_class.encode(user) }.to raise_error(ArgumentError, /32 bytes/)
        expect { described_class.decode("header.payload.sig") }.to raise_error(ArgumentError, /32 bytes/)
      end

      ENV.delete("JWT_SECRET")
      allow(Rails.application).to receive(:secret_key_base).and_return("short-fallback")
      expect { described_class.encode(user) }.to raise_error(ArgumentError, /32 bytes/)
    end
  end

  def sign_raw_token(payload, key)
    header_segment = Base64.urlsafe_encode64({ alg: "HS256" }.to_json, padding: false)
    payload_segment = Base64.urlsafe_encode64(payload.to_json, padding: false)
    signing_input = "#{header_segment}.#{payload_segment}"
    signature = OpenSSL::HMAC.digest(OpenSSL::Digest::SHA256.new, key, signing_input)
    "#{signing_input}.#{Base64.urlsafe_encode64(signature, padding: false)}"
  end
end
