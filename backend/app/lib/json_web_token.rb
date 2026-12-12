class JsonWebToken
  ALGORITHM = "HS256"
  EXPIRATION = 24.hours
  REQUIRED_CLAIMS = %w[sub iat exp].freeze

  class << self
    def encode(user)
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
    rescue JWT::DecodeError
      nil
    end

    private

    def secret_key
      Rails.application.secret_key_base
    end

    def valid_payload?(payload)
      payload.is_a?(Hash) &&
        payload["sub"].is_a?(Integer) && payload["sub"].positive? &&
        payload["iat"].is_a?(Numeric) &&
        payload["exp"].is_a?(Numeric)
    end
  end
end
