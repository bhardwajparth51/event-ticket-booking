module Api
  class AuthController < ApplicationController
    REGISTER_FIELDS = %i[email password password_confirmation].freeze

    def register
      field_errors = credential_field_errors(REGISTER_FIELDS)
      return render json: { errors: field_errors }, status: :unprocessable_content if field_errors.any?

      user = User.new(register_params)

      if user.save
        render json: { user: user_response(user) }, status: :created
      else
        render json: { errors: user.errors.full_messages }, status: :unprocessable_content
      end
    rescue ActiveRecord::RecordNotUnique
      user.errors.add(:email, :taken)
      render json: { errors: user.errors.full_messages }, status: :unprocessable_content
    end

    def login
      unless valid_credential_string?(params[:email]) && valid_credential_string?(params[:password])
        return render json: { error: "Invalid email or password" }, status: :unauthorized
      end

      user = User.authenticate_by(email: login_params[:email], password: login_params[:password])

      if user
        render json: { token: JsonWebToken.encode(user), user: user_response(user) }, status: :ok
      else
        render json: { error: "Invalid email or password" }, status: :unauthorized
      end
    end

    private

    def credential_field_errors(fields)
      fields.filter_map do |field|
        value = params[field]
        next if value.nil?

        if !value.is_a?(String)
          "#{field.to_s.humanize} must be a string"
        elsif value.include?("\x00")
          "#{field.to_s.humanize} cannot contain null bytes"
        end
      end
    end

    def valid_credential_string?(value)
      value.is_a?(String) && !value.include?("\x00")
    end

    def register_params
      params.permit(*REGISTER_FIELDS)
    end

    def login_params
      params.permit(:email, :password)
    end

    def user_response(user)
      {
        id: user.id,
        email: user.email,
        role: user.role
      }
    end
  end
end
