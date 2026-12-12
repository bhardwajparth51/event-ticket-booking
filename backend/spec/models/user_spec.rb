require "rails_helper"

RSpec.describe User, type: :model do
  describe "creation and defaults" do
    it "creates a valid user with the user role by default" do
      user = User.create!(
        email: "attendee@example.com",
        password: "password123",
        password_confirmation: "password123"
      )

      expect(user).to be_persisted
      expect(user.role).to eq("user")
      expect(user).to be_user
    end
  end

  describe "email normalization and uniqueness" do
    it "normalizes email by stripping whitespace and downcasing" do
      user = create(:user, email: "  Alice@Example.COM  ")

      expect(user.email).to eq("alice@example.com")
    end

    it "requires email to be present and reasonably formatted" do
      [ nil, "", "   ", "not-an-email", "@example.com", "user@", "user name@example.com" ].each do |invalid_email|
        expect(build(:user, email: invalid_email)).not_to be_valid
      end
    end

    it "enforces case-insensitive uniqueness at the model and database levels" do
      existing = create(:user, email: "alice@example.com")
      duplicate = build(:user, email: "  ALICE@EXAMPLE.COM  ")

      expect(duplicate).not_to be_valid
      expect(duplicate.errors[:email]).to be_present

      expect {
        User.connection.execute(
          "INSERT INTO users (email, password_digest, role, created_at, updated_at) " \
          "VALUES ('ALICE@EXAMPLE.COM', #{User.connection.quote(existing.password_digest)}, 'user', NOW(), NOW())"
        )
      }.to raise_error(ActiveRecord::RecordNotUnique)
    end
  end

  describe "password security" do
    it "hashes the password with BCrypt instead of storing plaintext" do
      user = create(:user, password: "password123")

      expect(user.password_digest).to be_present
      expect(user.password_digest).not_to eq("password123")
      expect(BCrypt::Password.new(user.password_digest)).to eq("password123")
      expect(user.authenticate("password123")).to eq(user)
      expect(user.authenticate("wrong-password")).to be_falsey
    end

    it "enforces an 8-character minimum password length" do
      expect(build(:user, password: "a" * 7)).not_to be_valid
      expect(build(:user, password: "a" * 8)).to be_valid
    end

    it "enforces BCrypt's 72-byte limit at the exact byte boundary" do
      ascii_at_limit = build(:user, password: "a" * 72)
      multibyte_at_limit = build(:user, password: "é" * 36) # 72 bytes in UTF-8
      ascii_too_long = build(:user, password: "a" * 73)
      multibyte_too_long = build(:user, password: "é" * 37) # 74 bytes in UTF-8

      expect(ascii_at_limit).to be_valid
      expect(multibyte_at_limit).to be_valid
      expect(ascii_too_long).not_to be_valid
      expect(multibyte_too_long).not_to be_valid
    end

    it "requires password_confirmation when a password is supplied" do
      user_without_confirmation = User.new(email: "attendee@example.com", password: "password123")

      expect(user_without_confirmation).not_to be_valid
      expect(user_without_confirmation.errors[:password_confirmation]).to be_present
    end

    it "allows non-password updates on existing users without password_confirmation" do
      user = create(:user)

      expect { user.admin! }.not_to raise_error
      expect(user.reload).to be_admin
    end
  end

  describe "roles" do
    it "supports admin role and rejects unknown roles" do
      admin = create(:user, role: "admin")
      expect(admin).to be_admin

      invalid_role_user = build(:user, role: "superadmin")
      expect(invalid_role_user).not_to be_valid
      expect(invalid_role_user.errors[:role]).to be_present
    end
  end

  describe "database constraints" do
    it "enforces the role check constraint at the database level" do
      digest = User.connection.quote("$2a$04$invalidcheckconstraintdigest")

      expect {
        User.transaction(requires_new: true) do
          User.connection.execute(
            "INSERT INTO users (email, password_digest, role, created_at, updated_at) " \
            "VALUES ('badrole@example.com', #{digest}, 'superadmin', NOW(), NOW())"
          )
        end
      }.to raise_error(ActiveRecord::StatementInvalid, /users_role_check/)
    end

    it "enforces NOT NULL constraints on email, password_digest, and role" do
      digest = User.connection.quote("$2a$04$notnullconstraintdigest")

      [
        "INSERT INTO users (email, password_digest, role, created_at, updated_at) VALUES (NULL, #{digest}, 'user', NOW(), NOW())",
        "INSERT INTO users (email, password_digest, role, created_at, updated_at) VALUES ('a@example.com', NULL, 'user', NOW(), NOW())",
        "INSERT INTO users (email, password_digest, role, created_at, updated_at) VALUES ('b@example.com', #{digest}, NULL, NOW(), NOW())"
      ].each do |sql|
        expect {
          User.transaction(requires_new: true) { User.connection.execute(sql) }
        }.to raise_error(ActiveRecord::NotNullViolation)
      end
    end
  end

  describe "serialization safety" do
    it "excludes password_digest from as_json and to_json including explicit option overrides" do
      user = create(:user, email: "safe@example.com", password: "password123")

      expect(user.as_json).not_to have_key("password_digest")
      expect(JSON.parse(user.to_json)).not_to have_key("password_digest")
      expect(user.as_json(only: %i[id email password_digest])).to eq(
        "id" => user.id,
        "email" => "safe@example.com"
      )
      expect(user.as_json(except: :role)).not_to include("role", "password_digest")
      expect(user.authenticate("password123")).to eq(user)
    end
  end
end
