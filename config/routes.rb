Rails.application.routes.draw do
  resource :session
  resources :passwords, param: :token

  root "dashboard#index"

  post "active_server", to: "active_servers#update", as: :active_server

  resources :zones, constraints: { id: /[^\/]+/ }, only: %i[index show new create update destroy] do
    member do
      post :notify
      post :axfr_retrieve
      post :rectify
      get :template_preview
      post :apply_template
      post :create_ptr_zone
      post :dismiss_ptr_prompt
      post :delete_ptr_records
      post :dismiss_ptr_delete_prompt
    end
    resources :rrsets, only: %i[new create edit update destroy], controller: "zone_rrsets"
  end

  resources :templates, controller: "record_templates"
  resources :audit_logs, only: %i[index show]

  namespace :settings do
    root to: redirect("/settings/servers")
    resources :servers, controller: "pdns_servers", except: %i[show] do
      member do
        post :test_connection
        post :set_default
      end
    end
    resource :diagnostics, only: %i[show] do
      post :flush_cache
    end
    resource :app, only: %i[show update], controller: "app_settings"
    resources :users, except: %i[show]
  end

  get "up" => "rails/health#show", as: :rails_health_check
end
