Rails.application.routes.draw do
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  namespace :api do
    post "auth/register", to: "auth#register"
    post "auth/login", to: "auth#login"

    resources :events, only: %i[index create update destroy] do
      get "search", on: :collection
      post "add-seats", on: :member, to: "events#add_seats"
      post "book", on: :member, to: "bookings#create"
    end

    get "bookings/me", to: "bookings#me"
    post "bookings/:id/cancel", to: "bookings#cancel"

    namespace :v1 do
      get "health", to: "health#show"
    end
  end
end
