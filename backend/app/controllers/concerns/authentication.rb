module Authentication
  extend ActiveSupport::Concern

  def current_user
    return @current_user if defined?(@current_user)

    @current_user = user_from_token
  end

  def authenticate_user!
    render json: { error: "Unauthorized" }, status: :unauthorized unless current_user
  end

  def require_admin!
    return authenticate_user! unless current_user

    render json: { error: "Forbidden" }, status: :forbidden unless current_user.admin?
  end

  private

  def user_from_token
    token = bearer_token
    return nil unless token

    payload = JsonWebToken.decode(token)
    return nil unless payload

    User.find_by(id: payload[:sub])
  end

  def bearer_token
    header = request.headers["Authorization"]
    return nil unless header.is_a?(String) && header.valid_encoding? && header.ascii_only?

    scheme, token, extra = header.strip.split(/\s+/, 3)
    return nil unless scheme&.casecmp?("Bearer") && token.present? && extra.nil?

    token
  end
end
