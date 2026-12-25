# frozen_string_literal: true

class AdminConstraint
  def matches?(request)
    return false unless request.session[:user_id]
    user = User.find_by(id: request.session[:user_id], confirmed: true)
    user&.admin?
  end
end

Rails.application.routes.draw do
  # Mission Control for job monitoring and Flipper feature flags - admin only
  constraints(AdminConstraint.new) do
    mount MissionControl::Jobs::Engine, at: "/jobs"
    mount Flipper::UI.app(Flipper) => "/flipper"
  end

  # OAuth 2 provider (Doorkeeper) + Model Context Protocol server for Claude web.
  #
  # Discovery/authorization flow used by Claude web:
  #   1. POST /mcp -> 401 with WWW-Authenticate pointing at the resource metadata
  #   2. GET  /.well-known/oauth-protected-resource   (RFC 9728)
  #   3. GET  /.well-known/oauth-authorization-server  (RFC 8414)
  #   4. POST /oauth/register  (RFC 7591 Dynamic Client Registration)
  #   5. GET  /oauth/authorize + POST /oauth/token  (PKCE authorization code grant)
  #   6. POST /mcp with a bearer token
  use_doorkeeper

  # Dynamic Client Registration (RFC 7591) - Doorkeeper does not ship this endpoint.
  post "/oauth/register", to: "oauth/registrations#create"

  # OAuth discovery metadata. The path-suffixed variants support clients that append the
  # protected resource path (e.g. `/.well-known/oauth-protected-resource/mcp`).
  # Android App Links: lets the sign-in link in the email open the app.
  get "/.well-known/assetlinks.json", to: "well_known#assetlinks"
  get "/.well-known/oauth-protected-resource", to: "well_known#oauth_protected_resource"
  get "/.well-known/oauth-protected-resource/*resource", to: "well_known#oauth_protected_resource"
  get "/.well-known/oauth-authorization-server", to: "well_known#oauth_authorization_server"
  get "/.well-known/oauth-authorization-server/*resource", to: "well_known#oauth_authorization_server"

  # MCP Streamable HTTP transport endpoint.
  match "/mcp", to: "mcp#handle", via: %i[get post delete]

  namespace :api do
    # Recordings with their timed transcripts, for apps that play them to learners
    resources :voice_recordings, only: [:index, :show] do
      post 'diarization_webhook', to: 'voice_recordings/diarization_webhooks#create'
    end

    # Telegram Bot API webhook. No handshake to answer: setWebhook is a one-off
    # call at setup, and the secret comes back in a header on every delivery.
    post "telegram/webhook", to: "telegram/webhooks#create"

    # Signing in to an app (the Android listening app): ask for a link by email,
    # then swap the link's token for an API token.
    resources :login_requests, only: :create
    resources :sessions, only: :create

    # Text to Speech API endpoint
    resources :text_to_speech, only: [:create]

    # Public API for confirmed transcriptions
    resources :transcriptions, only: [:index, :show]

    # Island context: find Mayo dialect entries relevant to a Caotharnach island description
    resources :island_context, only: [:create]

    # Questions to native speakers, asked from other apps on behalf of their learners
    resources :questions, only: [:create, :show]
    
    # OpenAPI schema
    get 'openapi', to: 'openapi#show', defaults: { format: 'json' }
  end

  resources :registrations, only: [:new, :create]
  resources :voice_recordings do
    collection do
      get :tags
    end
    resources :dictionary_entries, module: :voice_recordings, only: [:index, :create, :update] do
      member do
        post :confirm
        post :deconfirm
      end
    end
    resource :claim, module: :voice_recordings, only: [:create, :destroy]
    resource :check, module: :voice_recordings, only: [:show, :update]
    resources :speakers, module: :voice_recordings, only: [:index, :update] do
      collection do
        get :search
      end
    end
    member do
      get :preview
      get :add_region
      get :regions
      get :peaks
      get :import_status
      get 'subtitles(/:lang)', to: 'voice_recordings#subtitles', defaults: { format: 'vtt' }, as: :subtitles
      post :retranscribe
      post :autocorrect
    end
    resource :diarization, only: [:create]
    # Re-transcribing a recording and reviewing the result (#133, f133_retranscribe).
    resources :transcription_runs, only: [:create, :show], shallow: true do
      resource :acceptance, only: :create, module: :transcription_runs
      resource :dismissal, only: :create, module: :transcription_runs
      resource :timing, only: :create, module: :transcription_runs
    end
  end
  resources :transcription_candidates, only: :update do
    # Undoing a used retime: the old times and clip go back together.
    resource :reversion, only: :create, module: :transcription_candidates
  end

  resource :import, only: [:new, :create], module: :voice_recordings

  resources :tags

  resources :locations, only: [:show]

  resources :users do
    member do
      post :generate_api_token
      post :regenerate_api_token
      delete :revoke_api_token
    end
  end

  namespace :admin do
    root to: "dashboards#show"

    resources :recordings, only: [:index] do
      resource :processing, only: :create, module: :recordings
    end
    resources :training_progress, only: [:index]
    resources :assistant_edits, only: [:index]
    resources :assistant_suggestions, only: [:update]
    resources :transcription_runs, only: [:index]

    resources :api, only: [:index] do
      collection do
        post :generate
        post :regenerate
        delete :revoke
      end
    end

    resources :questions, only: [:index] do
      member do
        post :deliver
      end
    end

    resources :locations, only: [:index, :edit, :update] do
      member do
        post :geocode
      end
    end

    resources :users, only: [:index, :show, :new, :create, :edit, :update, :destroy] do
      member do
        post :telegram_invite
        post :approve
        post :reject
        post :generate_api_token
        post :regenerate_api_token
        post :revoke_api_token
      end
      collection do
        post :bulk_approve
        post :bulk_reject
      end
    end
  end
  
  resources :admin_emails do
    member do
      post :send_email
      post :send_to_self
    end
  end

  scope controller: :sessions do
    get "login" => :new
    get 'login_with_token/:token' => :login_with_token, as: :login_with_token
    post "login" => :create
    delete "logout" => :destroy
  end

  resource :reify, only: :create

  resources :dictionary_entries do
    post :update_region, on: :member
    post :generate_audio, on: :member
  end

  resources :login_requests, only: [:new, :create]
  # Where the emailed app sign-in link lands when the app is not installed.
  get "app_login/:token", to: "app_logins#show", as: :app_login

  resource :password, only: [:edit, :update]

  # Progressive web app: the learner installs this to the home screen so asking
  # a question is tap, hold, release.
  # Formats are pinned rather than negotiated: Rails' stock version of these
  # routes resolves the template off the Accept header, which 500s for a client
  # that asks for text/html.
  get "manifest" => "rails/pwa#manifest", as: :pwa_manifest, defaults: {format: :json}
  get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker, defaults: {format: :js}

  get 'home', to: 'home#index'
  resource :about, only: :show, controller: "about"

  # API Documentation
  get 'api/docs', to: 'api_docs#show', as: :api_docs
  
  resources :translator_leaderboard, only: [:index, :show], controller: 'translator_leaderboard'

  resources :questions, only: [:index, :new, :create, :show, :destroy] do
    # A draft is sent by creating its delivery.
    resource :delivery, only: [:create], module: :questions
  end

  # For details on the DSL available within this file, see https://guides.rubyonrails.org/routing.html
  # health
  get "up" => "health#show"
  
  # Speech service status lives on ABAIR's own status page.
  direct(:abair_status) { "https://status.abair.ie/status/main" }
  get "status", to: redirect("https://status.abair.ie/status/main")

  # Old Abairt: switch this browser back to the look from before the redesign.
  resource :classic_look, only: %i[create destroy]

  root to: 'application#root_redirect'
end
