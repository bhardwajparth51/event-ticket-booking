module Api
  class AuthController < ApplicationController
    def register
      user = User.new(register_params)

      if user.save
        render json: { user: user_response(user) }, status: :created
      else
        render json: { errors: user.errors.full_messages }, status: :unprocessable_content
      end
    end

    private

    def register_params
      params.permit(:email, :password, :password_confirmation)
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
