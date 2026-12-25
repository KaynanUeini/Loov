Rails.application.routes.draw do
  root "home#index"

  # Qual commit está em produção. Público e sem auth de propósito: o objetivo é
  # confirmar deploy sem depender de login.
  get 'version', to: 'version#show'
  # "Adicionar à agenda" da confirmação: .ics do agendamento por link assinado.
  get 'agenda/:token', to: 'agenda#show', as: :agenda, defaults: { format: :ics }
  # Lembrete da véspera — disparado pelo GitHub Actions (ver Internal::RemindersController).
  post 'internal/reminders', to: 'internal/reminders#create'

  devise_for :users, controllers: {
    sessions:      'sessions',
    registrations: 'users/registrations'
  }

  # ── Password reset (custom API + página HTML pra setar nova senha) ────────
  post 'password/forgot',     to: 'passwords#forgot'   # JSON pro app: dispara email
  get  'password/edit',       to: 'passwords#edit'     # HTML: form pra digitar nova senha
  post 'password/update',     to: 'passwords#update'   # HTML form submit

  # /car_washes — mantido pois o app mobile chama aqui em JSON pra listar
  # lava-rápidos. Web HTML redireciona pra home dentro do controller
  # (ver CarWashesController#index).
  resources :car_washes do
    resources :appointments, only: [:create]
    member do
      get 'manage'
      get 'available_times'
    end
  end

  resources :appointments, only: [:new, :create, :index, :show] do
    member do
      delete :cancel
      get    :help
      post   :ajuda
      post   :authorized
    end
  end

  # ── ABA DISPONÍVEIS ───────────────────────────────────────────────────────
  # Rota de carro até o lava-rápido, pro mapa do Agendado (RotaDeCarro).
  get "rota", to: "rotas#show", as: :rota

  resources :disponivel, only: [:index, :create, :show] do
    member do
      get   :confirmacao
      patch :cancel
      post  :authorized
      post  :simular_pix
    end
    collection do
      get :checkout
      get :ativo
    end
  end

  # ── STRIPE WEBHOOK ────────────────────────────────────────────────────────
  post 'webhooks/stripe', to: 'webhooks#stripe', as: :stripe_webhook

  # ── PUSH TOKENS (mobile) ──────────────────────────────────────────────────
  post   'push_tokens',            to: 'push_tokens#create'
  get    'push_tokens/diagnostic', to: 'push_tokens#diagnostic'
  delete 'push_tokens/:token',     to: 'push_tokens#destroy', constraints: { token: /[^\/]+/ }

  # Chat de suporte no site (qualquer papel).
  get 'suporte', to: 'suporte#show', as: :suporte

  # Páginas públicas: ajuda, termos, privacidade, sobre e créditos (o app abre com ?app=1).
  get 'ajuda',     to: 'paginas#ajuda',       as: :ajuda
  get 'ajuda/:id', to: 'paginas#artigo',      as: :ajuda_artigo, constraints: { id: /[a-z0-9-]+/ }
  get 'termos',    to: 'paginas#termos',      as: :termos
  get 'privacidade', to: 'paginas#privacidade', as: :privacidade
  get 'sobre',     to: 'paginas#sobre',       as: :sobre
  get 'creditos',  to: 'paginas#creditos',    as: :creditos

  # Conta de login (qualquer papel) pelo app: trocar e-mail e excluir.
  get    'account',       to: 'accounts#show'
  patch  'account/email', to: 'accounts#update_email'
  delete 'account',       to: 'accounts#destroy'

  namespace :client do
    resource :profile, only: [:show, :edit, :update] do
      collection do
        post   :attach_payment_method
        delete :remove_payment_method
      end
    end
    resources :reviews,    only: [:create, :update]
    resources :favorites,  only: [:index, :create, :destroy]
    get 'lugar',                to: 'lugares#show'
    get 'lugar/busca',          to: 'lugares#busca'
    # Carros do cliente (o principal e os outros)
    resources :vehicles, only: [:index, :create, :update, :destroy] do
      post :principal, on: :member
    end
    get 'loyalty_cards',        to: 'loyalty_cards#index'
    get 'loyalty_cards/nearby', to: 'loyalty_cards#nearby'
    get 'rewards',              to: 'rewards#index'
    # Cartas Loov (coleção, abrir carta, carro da rota)
    get   'cartas',             to: 'cartas#index', as: :cartas
    post  'cartas',             to: 'cartas#create'
    patch 'cartas/rota',        to: 'cartas#rota',  as: :cartas_rota
    get 'rewards/preview',      to: 'rewards#preview'
    get  'tour',      to: 'tours#show'
    post 'tour/seen', to: 'tours#seen'

    resources :notifications, only: [:index] do
      member do
        patch :read
      end
      collection do
        post :read_all
      end
    end

    resources :support_tickets, only: [:index, :create] do
      member do
        post  :message
        patch :close
        post  :seen
      end
    end
  end

  namespace :owner do
    # Cabeçalho do Perfil ("Mais") do app: números do dia/mês e o lava-rápido.
    get   'profile_summary',           to: 'profile_summaries#show'
    get   'car_wash',                  to: 'car_wash#show'
    patch 'car_wash',                  to: 'car_wash#update'
    get   'car_wash/slot_diagnostics', to: 'car_wash#slot_diagnostics'

    # Cliente de Last Minute que diz não ter sido atendido: o dono responde.
    get  'nao_atendidos',               to: 'nao_atendidos#index'
    post 'nao_atendidos/:id/confirmar', to: 'nao_atendidos#confirmar', as: :nao_atendido_confirmar
    post 'nao_atendidos/:id/contestar', to: 'nao_atendidos#contestar', as: :nao_atendido_contestar

    # Pausa do Last Minute — um toque no dashboard do dono.
    patch  'car_wash/pause', to: 'car_wash#pause'
    delete 'car_wash/pause', to: 'car_wash#resume'

    get  'onboarding',          to: 'onboarding#show',          as: :onboarding
    get  'onboarding/status',   to: 'onboarding#status',        as: :onboarding_status
    post 'onboarding/car_wash', to: 'onboarding#save_car_wash', as: :onboarding_car_wash
    get  'localizar',           to: 'onboarding#localizar',     as: :localizar
    post 'onboarding/hours',    to: 'onboarding#save_hours',    as: :onboarding_hours
    post 'onboarding/services', to: 'onboarding#save_services', as: :onboarding_services
    get  'loyalty_program', to: 'loyalty_programs#show', as: :loyalty_program
    post 'loyalty_program', to: 'loyalty_programs#upsert'
    patch 'checkins/:id/cancel', to: 'checkins#cancel', as: :checkin_cancel

    # Ficha do carro na entrada (só app, por enquanto).
    # Hora Off e Hora Pico: grade, limites e as duas funções (PrecoDinamico).
    get   'hora_off', to: 'hora_off#show'
    patch 'hora_off', to: 'hora_off#update'

    # Logo do lava-rápido: URL de envio pro R2, confirmação e remoção.
    post   'logo/envio', to: 'logo#envio'
    patch  'logo',       to: 'logo#update'
    delete 'logo',       to: 'logo#destroy'

    # Foto de capa da página do lava-rápido: mesmo caminho do logo.
    post   'capa/envio', to: 'capa#envio'
    patch  'capa',       to: 'capa#update'
    delete 'capa',       to: 'capa#destroy'

    get   'vehicle_checks/settings',              to: 'vehicle_checks#settings'
    patch 'vehicle_checks/settings',              to: 'vehicle_checks#settings_update'
    get   'vehicle_checks',                       to: 'vehicle_checks#index'
    get   'vehicle_checks/:id',                   to: 'vehicle_checks#show', as: :vehicle_check
    get   'ficha',                                to: 'vehicle_checks#page', as: :ficha
    get   'ficha/placa/:placa',                   to: 'vehicle_checks#placa_page', as: :ficha_placa
    get   'ficha/:id',                            to: 'vehicle_checks#ficha_page', as: :ficha_ver, constraints: { id: /\d+/ }
    post  'checkins/:id/vehicle_check/uploads',   to: 'vehicle_checks#uploads'
    post  'checkins/:id/vehicle_check/photo',     to: 'vehicle_checks#photo'
    post  'checkins/:id/vehicle_check/conferir',  to: 'vehicle_checks#conferir'
    post  'checkins/:id/vehicle_check',           to: 'vehicle_checks#create'

    resources :attendant_invitations, only: [:index, :create, :destroy] do
      collection do
        get  ':token/accept', to: 'attendant_invitations#accept',    as: :accept
        post ':token/accept', to: 'attendant_invitations#do_accept', as: :do_accept
      end
    end

    # JSON API — gestão de funcionários pelo app do dono
    resources :attendants, only: [:index, :create, :destroy] do
      collection do
        post :direct,     action: :create_direct
        get  :diagnostic, action: :diagnostic
      end
    end
    delete 'attendants/invitations/:id', to: 'attendants#destroy_invitation', as: :destroy_attendant_invitation
    delete 'attendants/car_wash/:id',    to: 'attendants#destroy_car_wash',  as: :destroy_owner_car_wash

    resources :messages, only: [:index, :create] do
      collection do
        get :clients_today
      end
    end

    resources :pending_changes, only: [:index] do
      member do
        patch :approve
        patch :reject
      end
    end

    resources :closures, only: [:index, :create, :destroy]
    resources :car_wash_appointments, only: [:index, :show]

    get  'financial_tracking', to: 'financial_tracking#index'
    get  'financial_tracking/detail', to: 'financial_tracking#detail'
    get  'financial_tracking/last_minute', to: 'financial_tracking#last_minute'
    get  'financial_report',   to: 'financial_reports#show'
    get  'ai_insights',        to: 'ai_insights#show'
    get  'ai_insights/status', to: 'ai_insights#status'
    post 'ai_insights',        to: 'ai_insights#create'
    post 'ai_insights/input',  to: 'ai_insights#input'

    resources :monthly_costs, only: [:index, :destroy] do
      collection do
        get  :edit
        post :upsert
      end
    end

    get   'checkins/today',              to: 'checkins#today',          as: :checkins_today
    # Terceira coluna do painel (Tempo, Vagas livres, Amanhã).
    get   'painel_lateral',              to: 'painel_lateral#show',     as: :painel_lateral
    post  'checkins/walk_in',            to: 'checkins#walk_in',        as: :checkin_walk_in
    patch 'checkins/:id/attend',         to: 'checkins#attend',         as: :checkin_attend
    patch 'checkins/:id/no_show',        to: 'checkins#no_show',        as: :checkin_no_show
    patch 'checkins/:id/revert',         to: 'checkins#revert',         as: :checkin_revert
    patch 'checkins/:id/update_service', to: 'checkins#update_service', as: :checkin_update_service
    patch 'checkins/:id/apply_reward',   to: 'checkins#apply_reward',   as: :checkin_apply_reward

    resources :disponivel_acceptance, only: [:index, :show] do
      collection do
        get :diagnostic
      end
      member do
        patch :accept
        patch :reject
        post  :seen
      end
    end

    resources :support_tickets, only: [:index, :create] do
      member do
        post  :message
        patch :close
        post  :seen
      end
    end

    resources :notifications, only: [:index] do
      member do
        patch :read
      end
      collection do
        post :read_all
      end
    end
  end

  namespace :admin do
    post 'nao_atendidos/:id/decidir', to: 'support_tickets#decidir_nao_atendido', as: :decidir_nao_atendido
    get 'dashboard',          to: 'dashboard#index',    as: :dashboard
    get 'dashboard/stats',    to: 'dashboard#stats',    as: :dashboard_stats
    get 'dashboard/activity', to: 'dashboard#activity', as: :dashboard_activity
    post 'ceo_assistant/analyze', to: 'ceo_assistant#analyze', as: :ceo_assistant_analyze

    # ── Outreach (prospecção semiautomatizada) ─────────────────────
    get    'outreach',                to: 'outreach#index',         as: :outreach_index
    post   'outreach/import',         to: 'outreach#import',        as: :outreach_import
    post   'outreach/search_google',  to: 'outreach#search_google', as: :outreach_search_google
    post   'outreach/import_google',  to: 'outreach#import_google', as: :outreach_import_google
    get    'outreach/:id',          to: 'outreach#show',   as: :outreach_lead
    patch  'outreach/:id',          to: 'outreach#update'
    delete 'outreach/:id',          to: 'outreach#destroy'
    post   'outreach/:id/generate_message', to: 'outreach#generate_message', as: :outreach_generate
    # match GET+POST: GET cai no controller que redireciona pro detalhe
    match  'outreach/:id/mark_sent',        to: 'outreach#mark_sent',        via: [:get, :post], as: :outreach_mark_sent
    patch  'outreach/:id/status',           to: 'outreach#update_status',    as: :outreach_status
    post   'outreach/:id/meeting',          to: 'outreach#schedule_meeting', as: :outreach_meeting

    resources :users, only: [:index, :show] do
      member do
        patch :block
        patch :unblock
        patch :change_role
      end
    end

    resources :car_washes, only: [:index, :show] do
      collection { get :parados }
      member do
        patch :deactivate
        patch :activate
      end
    end

    resources :appointments, only: [:index, :show] do
      member { patch :cancel }
    end

    get  'financial',        to: 'financial#index',  as: :financial
    get  'financial/export', to: 'financial#export', as: :financial_export
    get  'financial/simulador', to: 'financial#simulador', as: :financial_simulador

    resources :support_tickets, only: [:index] do
      member do
        post   :message
        patch  :resolve
        patch  :reopen
        post   :approve_draft
        delete :discard_draft
        post   :run_agent
      end
    end
  end
end
