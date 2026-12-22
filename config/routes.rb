Rails.application.routes.draw do
  ActiveAdmin.routes(self)
  require 'sidekiq/web'
  mount Sidekiq::Web, at: '/sidekiq', constraints: AdminConstraint.new

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  get "discourse/sso"
  get "discuss" => 'discourse#embed'

  resources :jobs
  resources :lab_taggings
  resources :pages, only: [:index, :show]

  get "metrics", to: "static#metrics"
  get "signin" => "sessions#new", :as => "signin"
  get "signout" => "sessions#destroy", :as => "signout"
  get "styleguide", to: "static#styleguide"
  get '/robots.txt' => 'robots#robots', :format => :txt
  get 'stats', to: 'static#stats'
  get 'version', to: 'static#version'

  resources :sessions

  constraints(WwwSubdomain) do
    get "activity" => "activities#index", :as => "activity"
    resources :featured_images
    resources :organizations, only: [:index, :show, :new, :create, :edit, :update] do
      resources :lab_organizations, controller: 'organizations/lab_organizations' do
        member do
          post :accept
        end
      end
    end

    get "verify_email(/:id)", to: "users#verify_email", as: "verify_email"

    %w(tos privacy-policy cookie-policy about choose_locale country_guess fftransfer).each do |action|
      underscored = action.underscore
      get action => "static##{underscored}", as: underscored
    end

    resources :machines
    resources :brands
    resources :comments, only: [:create]

    resources :recoveries do
      collection do
        get :check_inbox
      end
    end

    ## TODO: redirect old project urls to new project urls
    get "projects" => "redirects#projects"
    get "projects/:something" => "redirects#projects"

    get "signup" => "users#new", :as => "signup"
    get "settings" => "users#edit", :as => "settings"
    get "change_password" => "users#change_password", :as => "password"
    patch "update_password" => "users#update_password"
    delete "settings" => "users#destroy"

    get "resend_verification_email" => "users#resend_verification_email"

    namespace :backstage do
      get "users/list" => "users#list"
      resources :users do
        resources :roles, controller: 'users/roles', only: [:index, :new, :create, :destroy]
      end
      resources :employees, only: [:index]
      resources :pages, expect: [:show]
      resources :organizations, only: [:index]
      resources :my_labs, only: [:index]
      resources :events, only: [:index]
      get "projects" => "redirects#projects"
      get "my_projects" => "redirects#myprojects"

      # resources :my_projects, only: [:index]
      # resources :projects, only: [:index, :destroy] do
      #   patch :visible
      #   patch :hidden
      # end
      resources :to_approve_labs, only: [:index]

      get "manager" => "labs_manager#index"

      resources :labs do
        member do
          patch :approve
          patch :reject
          patch :remove
          patch :referee_approves
          patch :referee_rejects
          get   :request_more_info, to: 'labs#edit_request_more_info'
          patch :request_more_info
          patch :referee_requests_admin_approval
          patch :admin_approves
          patch :admin_rejects
          patch :add_more_info
        end
      end

      root to: 'labs#index'
    end

    resources :employees do
      member do
        patch :approve
      end
    end

    get 'events' => 'events#index', as: 'events'

    resources :search, only: [:index]

    # Disabling projects routes now implemented in projects.fablabs.io
    # resources :projects do
    #   collection do
    #     get '/tags', action: :search
    #     get '/lab/:slug', action: :search
    #     get :map
    #     get :embed
    #   end
    #   get 'mapdata', on: :collection
    #   resources :steps do
    #     resources :links
    #   end
    # end

    resources :referee_approval_processes, only: [:destroy]
    resources :contributions, only: [:destroy]
    resources :collaborations, only: [:destroy]
    resources :documents, only: [:destroy]
    resources :facilities, only: [:destroy]

    resources :users do
      resources :favourites, only: [:create, :destroy]
      resources :grades, only: [:create, :destroy]
    end

    get "/labs/docs/:page" => "labs#docs"

    resources :labs do
      resources :events
      resources :admin_applications
      resources :role_applications
      resources :employees
      resources :academics

      get 'mapdata', on: :collection
      member do
        get :manage_admins
      end
      collection do
        get :map
        get :embed
        get :list
      end
    end

    namespace :api, defaults: { format: :json } do
      get 'me' => 'profile#show'
      
      # admin routes (for academany scripts)
      get 'users/:slug' => 'users#get_user'
      post 'users' => 'users#create_user'
      post 'users/search' => 'users#search_users'

      get 'labs' => 'labs#index'
    end

    use_doorkeeper do
      controllers :applications => 'oauth/applications'
    end

    root to: 'static#alt'

    # Redirect any slug which matches a lab (there are requests in logs)
    get ':id' => 'redirects#show'

    match '*unmatched', to: 'application#error_not_found', via: :all
  end

  constraints(ApiSubdomain) do

    use_doorkeeper do
      skip_controllers :applications, :authorized_applications
    end

    get '/' => 'static#api'

    scope '/0' do
      get 'me' => 'api/profile#show'
      get 'labs', to: 'api/labs#index'
      # TODO: future redirect instead of proxy
      # get 'labs', to: redirect(status: 301, path: '/api/labs', subdomain: 'www')
    end

    match '*unmatched', to: 'api/legacy#index', via: [:get, :post, :put]

  end
end
