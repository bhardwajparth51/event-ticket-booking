module Api
  class AuthController < ApplicationController
    def register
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
      user = User.authenticate_by(email: login_params[:email], password: login_params[:password])

      if user
        render json: { token: JsonWebToken.encode(user), user: user_response(user) }, status: :ok
      else
        render json: { error: "Invalid email or password" }, status: :unauthorized
      end
    end

    private

    def register_params
      params.permit(:email, :password, :password_confirmation)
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
