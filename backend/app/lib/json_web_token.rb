class JsonWebToken
  ALGORITHM = "HS256"
  EXPIRATION = 24.hours
  MIN_SECRET_BYTES = 32
  REQUIRED_CLAIMS = %w[sub iat exp].freeze

  class << self
    def encode(user)
      raise ArgumentError, "Cannot encode JWT for an unsaved or invalid user" unless valid_user?(user)

      issued_at = Time.current
      payload = {
        sub: user.id,
        iat: issued_at.to_i,
        exp: (issued_at + EXPIRATION).to_i
      }

      JWT.encode(payload, secret_key, ALGORITHM)
    end

    def decode(token)
      return nil unless token.is_a?(String) && token.valid_encoding? && token.ascii_only? && token.present?

      payload, = JWT.decode(
        token,
        secret_key,
        true,
        {
          algorithm: ALGORITHM,
          required_claims: REQUIRED_CLAIMS,
          verify_iat: true
        }
      )

      return nil unless valid_payload?(payload)

      payload.with_indifferent_access
    rescue JWT::TokenError
      nil
    end

    private

    def secret_key
      key = if ENV.key?("JWT_SECRET")
              ENV["JWT_SECRET"]
            elsif Rails.env.local?
              Rails.application.secret_key_base
            else
              ENV.fetch("JWT_SECRET")
            end

      unless key.is_a?(String) && key.bytesize >= MIN_SECRET_BYTES
        raise ArgumentError, "JWT signing secret must be at least #{MIN_SECRET_BYTES} bytes"
      end

      key
    end

    def valid_user?(user)
      user.is_a?(User) &&
        user.persisted? &&
        positive_integer?(user.id) &&
        (!user.changed? || user.valid?)
    end

    def valid_payload?(payload)
      payload.is_a?(Hash) &&
        positive_integer?(payload["sub"]) &&
        positive_integer?(payload["iat"]) &&
        positive_integer?(payload["exp"]) &&
        payload["exp"] > payload["iat"]
    end

    def positive_integer?(value)
      value.is_a?(Integer) && value.positive?
    end
  end
end
