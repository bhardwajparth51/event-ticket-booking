class User < ApplicationRecord
  MIN_PASSWORD_LENGTH = 8

  has_secure_password

  has_many :bookings, dependent: :restrict_with_error

  enum :role, { user: "user", admin: "admin" }, default: :user, validate: true

  normalizes :email, with: ->(email) { email.strip.downcase }

  validates :email,
            presence: true,
            uniqueness: { case_sensitive: false },
            format: { with: URI::MailTo::EMAIL_REGEXP }

  # Require at least 8 characters; has_secure_password enforces BCrypt's 72-byte ceiling.
  validates :password, length: { minimum: MIN_PASSWORD_LENGTH }, allow_nil: true
  validates :password_confirmation, presence: true, unless: -> { password.nil? }

  private

  def attribute_names_for_serialization
    super - %w[password_digest]
  end
end
