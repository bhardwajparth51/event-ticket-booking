class MalformedRequestHandler
  def initialize(app)
    @app = app
  end

  def call(env)
    @app.call(env)
  rescue ActionDispatch::Http::Parameters::ParseError,
         ActionController::BadRequest,
         Rack::QueryParser::InvalidParameterError
    [
      400,
      { "content-type" => "application/json; charset=utf-8" },
      [ { error: "Malformed request" }.to_json ]
    ]
  end
end
