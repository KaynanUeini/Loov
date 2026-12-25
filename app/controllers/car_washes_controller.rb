class CarWashesController < ApplicationController
  # Lista do "Perto de você" guardada por 30 s (ver index). Na memória do
  # processo: com um processo só no Puma, todo mundo usa a mesma.
  LISTA_GUARDADA = ActiveSupport::Cache::MemoryStore.new(size: 16.megabytes)

  # Horários livres são públicos, como a página: quem ainda não entrou vê as
  # vagas e só faz login ao escolher uma. Exigir login aqui fazia a página de
  # quem não entrou dizer "Sem horários livres hoje" com a agenda aberta.
  before_action :authenticate_user!, except: [:index, :show, :available_times]
  before_action :set_car_wash, only: %i[show manage edit update destroy available_times]
  before_action :ensure_owner_or_attendant, only: [:manage]
  before_action :ensure_owner, only: [:edit, :update]
  # Excluir é só do dono da loja (atendente não apaga).
  before_action :ensure_dono_da_loja, only: [:destroy]
  # Cadastrar lava-rápido é de conta de parceiro (dono). Cliente que abria
  # /car_washes/new pela URL via o cadastro completo e podia criar uma loja
  # ativa; agora é levado ao cadastro de parceiro.
  before_action :ensure_parceiro, only: [:new, :create]
  # Mantém available_times e a listagem consistentes — se um pending_acceptance
  # venceu, não deve mais bloquear aquele slot nas próximas queries.
  before_action -> { Appointment.expire_stale_disponivel_acceptances! }, only: [:index, :show, :available_times]

  def index
    @car_washes = CarWash.no_ar # desativado ou sem terminar o cadastro não aparece

    if params[:search].present?
      @car_washes = @car_washes.where("name ILIKE ? OR address ILIKE ?", "%#{params[:search]}%", "%#{params[:search]}%")
    end

    if params[:group].present? && Service::GROUPS[params[:group]]
      group_categories = Service::GROUPS[params[:group]]
      if params[:service_title].present?
        @car_washes = @car_washes.joins(:services).where(services: { title: params[:service_title] }).distinct
      elsif params[:category].present? && group_categories.include?(params[:category])
        @car_washes = @car_washes.joins(:services).where(services: { category: params[:category] }).distinct
      else
        @car_washes = @car_washes.joins(:services).where(services: { category: group_categories }).distinct
      end
    end

    @groups                 = Service::GROUPS
    @selected_group         = params[:group]
    @selected_category      = params[:category]
    @selected_service_title = params[:service_title]

    if @selected_group == "Lavagem"
      @subcategories = Service.where(category: "Lavagem").distinct.pluck(:title).compact.sort
    elsif @selected_group.present? && Service::GROUPS[@selected_group]
      @subcategories = Service::GROUPS[@selected_group]
    else
      @subcategories = []
    end

    respond_to do |format|
      # /car_washes (listagem HTML) foi descontinuada — a home logada já
      # mostra os lava-rápidos com filtros. Redireciona pra raiz mantendo
      # query params (latitude/longitude) pra contexto.
      format.html { redirect_to root_path(request.query_parameters) }
      format.json do
        lat_param = params[:latitude].presence&.to_f
        lng_param = params[:longitude].presence&.to_f
        # Com um endereço escolhido, a lista parte dele, mas o Last Minute vale
        # só pra onde a pessoa está: ela vem em lm_latitude/lm_longitude (vazias
        # quando não se sabe).
        lm_lat, lm_lng = if params.key?(:lm_latitude)
          [params[:lm_latitude].presence&.to_f, params[:lm_longitude].presence&.to_f]
        else
          [lat_param, lng_param]
        end

        now_br       = Time.current.in_time_zone("America/Sao_Paulo")
        today_dow    = now_br.wday
        now_seconds  = now_br.seconds_since_midnight.to_i

        # A parte pesada (preço da Hora Off, avaliações, horário, fechamentos
        # de 80+ lava-rápidos) é igual pra quem está no mesmo lugar: fica
        # guardada 30 s, por filtro e posição arredondada (~100 m). Favorito
        # e distância exata são de cada um e entram depois, por pedido.
        chave = ["lista", params[:search], params[:group], params[:category], params[:service_title],
                 lat_param&.round(3), lng_param&.round(3), lm_lat&.round(3), lm_lng&.round(3)].join("|")
        linhas = LISTA_GUARDADA.fetch(chave, expires_in: 30.seconds) do
        collection = @car_washes.includes(:services, :operating_hours).to_a
        lat_param = lat_param&.round(3)
        lng_param = lng_param&.round(3)

        # Agrega rating em batch (evita N+1 ao somar/avg por lava-rápido).
        cw_ids = collection.map(&:id)
        rating_map = Review.where(car_wash_id: cw_ids)
                           .group(:car_wash_id)
                           .pluck(:car_wash_id, Arel.sql("AVG(rating)"), Arel.sql("COUNT(*)"))
                           .each_with_object({}) { |(id, avg, count), h|
                             h[id] = { avg: avg.to_f.round(1), count: count.to_i }
                           }

        # Pré-carrega ids favoritados em UMA query (batch) — evita N+1
        # e permite o mobile mostrar heart preenchido no card sem
        # precisar chamar /client/favorites separadamente.

        # Fechamentos que cobrem hoje, de todas as lojas numa consulta só. Antes
        # era cw.closed_on? por loja aberta — dezenas de idas ao banco (no Neon,
        # ~15 ms cada) a cada carregamento do "Perto de você".
        today = Date.current
        closed_today_ids = CarWashClosure
          .where(car_wash_id: cw_ids)
          .where("start_date <= ? AND end_date >= ?", today, today)
          .distinct.pluck(:car_wash_id).to_set

        # Selo Hora Off: só quem tem desconto pra achar nas próximas horas. A
        # ocupação vem numa consulta só pra todos que têm a Hora Off ligada.
        com_hora_off = collection.select { |cw| cw.hora_off_enabled && !closed_today_ids.include?(cw.id) }
        # Com o selo vem a melhor oferta agendável ("R$ 30 às 22h"), a mais
        # barata entre os serviços que entram na Hora Off.
        hora_off_ids    = Set.new
        hora_off_oferta = {}
        if com_hora_off.any?
          janela = PrecoDinamico::ESCADA.map(&:first).max + 3.hours
          Appointment.with_preloaded_occupancy(com_hora_off.map(&:id), from: now_br - 1.minute, to: now_br + janela) do
            com_hora_off.each do |cw|
              # Pausada: sem selo de Hora Off até voltar a receber.
              next if cw.pausado?(now_br)
              motor = PrecoDinamico.new(cw, agora: now_br)
              next unless motor.desconto_em_breve?
              hora_off_ids << cw.id
              # Sem posição ou longe demais pro Last Minute: a oferta só pode
              # ser de agendamento.
              perto = lm_lat && lm_lng && cw.has_valid_coordinates? &&
                      cw.distance_to([lm_lat, lm_lng], :km) <= RelevanciaLastMinute::RAIO_KM
              melhor = cw.services.filter_map { |s| motor.melhor_oferta(s, com_last_minute: perto)&.merge(service_id: s.id) }
                         .min_by { |o| [o[:preco], o[:slot]] }
              hora_off_oferta[cw.id] = oferta_json(melhor) if melhor
            end
          end
        end

        collection.map { |cw|
          # Hora de hoje do lava-rápido (pode não existir se fechado no dia)
          today_oh = cw.operating_hours.find { |oh| oh.day_of_week.to_i == today_dow }

          open_now = false
          if today_oh && today_oh.opens_at && today_oh.closes_at
            opens_sec  = today_oh.opens_at.seconds_since_midnight.to_i  rescue 0
            closes_sec = today_oh.closes_at.seconds_since_midnight.to_i rescue 86400
            open_now   = now_seconds >= opens_sec && now_seconds <= closes_sec
          end
          # CarWashClosure ativo bate hoje? Marca como fechado.
          open_now = false if open_now && closed_today_ids.include?(cw.id)
          # Pausada pelo dono: não recebe agora, então não entra em "Aberto
          # agora"; o card diz até quando.
          pausado_ate = (cw.paused_until.in_time_zone("America/Sao_Paulo").strftime("%H:%M") if open_now && cw.pausado?)
          open_now = false if pausado_ate

          rating_info = rating_map[cw.id] || { avg: 0.0, count: 0 }

          data = {
            id:            cw.id,
            name:          cw.name,
            logo_url:      cw.logo_url,
            address:       cw.address,
            logradouro:    cw.logradouro,
            numero:        cw.numero,
            bairro:        cw.bairro,
            cidade:        cw.cidade,
            uf:            cw.uf,
            city:          cw.cidade,
            state:         cw.uf,
            lat:           cw.latitude,
            lng:           cw.longitude,
            latitude:      cw.latitude,
            longitude:     cw.longitude,
            open_now:      open_now,
            pausado_ate:   pausado_ate,
            hora_off:      hora_off_ids.include?(cw.id),
            hora_off_oferta: hora_off_oferta[cw.id],
            rating_avg:    rating_info[:avg],
            reviews_count: rating_info[:count],
            services: cw.services.sort_by { |s| s.title.to_s }.map { |s|
              {
                id:          s.id,
                title:       s.title,
                price:       s.price.to_f,
                duration:    s.duration,
                category:    s.category,
                description: s.description
              }
            },
            operating_hours: cw.operating_hours.sort_by { |oh| oh.day_of_week.to_i }.map { |oh|
              {
                day_of_week: oh.day_of_week.to_i,
                opens_at:    oh.opens_at&.strftime('%H:%M'),
                closes_at:   oh.closes_at&.strftime('%H:%M')
              }
            }
          }
          data
        }
        end

        lat_param = params[:latitude].presence&.to_f
        lng_param = params[:longitude].presence&.to_f
        # Pré-carrega ids favoritados em UMA query — o mobile mostra o
        # coração preenchido sem chamar /client/favorites.
        favorited_ids = if user_signed_in? && current_user.client?
          current_user.favorite_car_washes.where(car_wash_id: linhas.map { |l| l[:id] }).pluck(:car_wash_id).to_set
        else
          Set.new
        end
        linhas = linhas.map do |l|
          l = l.merge(favorited: favorited_ids.include?(l[:id]))
          if lat_param && lng_param && l[:latitude].present? && l[:longitude].present? && l[:latitude].to_f != 0.0 && l[:longitude].to_f != 0.0
            l[:distance_km] = Geocoder::Calculations.distance_between([lat_param, lng_param], [l[:latitude], l[:longitude]], units: :km).round(2)
          end
          l
        end
        # Com posição: os com coordenada por distância, os sem no fim.
        if lat_param && lng_param
          com, sem = linhas.partition { |l| l[:distance_km] }
          linhas = com.sort_by { |l| l[:distance_km] } + sem
        end
        render json: linhas
      end
    end
  end

  def show
    @services    = @car_wash.services
    @appointment = Appointment.new(car_wash_id: @car_wash.id)

    respond_to do |format|
      format.html do
        @closures = @car_wash.car_wash_closures.where("end_date >= ?", Date.current)
        @detail   = detail_payload(@car_wash)
        # Visitante que tocar em "Agendar" vai pro login; ao entrar, volta
        # pra esta loja em vez de cair na home.
        store_location_for(:user, request.fullpath) unless user_signed_in?
      end
      format.json do
        render json: detail_payload(@car_wash)
      end
    end
  end

  # Mesmo payload do app (CarWashDetailScreen). A página HTML também usa:
  # vai embutido nela, então o site e o app leem exatamente os mesmos dados.
  private def detail_payload(cw)
    dist_exata = if params[:latitude].present? && params[:longitude].present? && cw.has_valid_coordinates?
      cw.distance_to([params[:latitude].to_f, params[:longitude].to_f], :km)
    end
    dist = dist_exata&.round(1)

    favorited = user_signed_in? && current_user.client? &&
      current_user.favorite_car_washes.exists?(car_wash_id: cw.id)

    # Rating real (média + contagem de Reviews)
    rating_stats = Review.where(car_wash_id: cw.id)
                         .pick(Arel.sql("COALESCE(AVG(rating), 0)"), Arel.sql("COUNT(*)"))
    rating_avg    = rating_stats[0].to_f.round(1)
    reviews_count = rating_stats[1].to_i
    # Resumo da aba Reviews: quantas notas de cada valor e as etiquetas mais
    # marcadas (só as que aparecem), da mais citada pra menos.
    rating_dist = Review.where(car_wash_id: cw.id).group(:rating).count
    tag_counts  = Review.where(car_wash_id: cw.id).where.not(tags: [nil, ""]).pluck(:tags)
                        .flat_map { |t| t.split(",").map(&:strip) }.reject(&:blank?).tally
                        .sort_by { |tag, n| [-n, tag] }.first(6)

    # Aberto agora? (operating_hours + nenhum CarWashClosure ativo)
    now_sp     = Time.current.in_time_zone("America/Sao_Paulo")
    today_oh   = cw.operating_hours.find_by(day_of_week: now_sp.wday)
    open_now   = open_at_time?(today_oh, now_sp) && !cw.closed_on?(now_sp.to_date)
    # Pausa do dono: a loja está no horário, mas não recebe agora. A página
    # mostra "Pausado" com a volta, em vez de "Aberto agora".
    pausado    = open_now && cw.pausado?(now_sp)

    # Próxima vaga (em minutos a partir de agora) — null se fechado o dia inteiro.
    next_slot_minutes = next_available_slot_minutes(cw, now_sp)
    # Last Minute só pra quem está no raio dele, como na vitrine, e pra isso a
    # página precisa saber onde o cliente está. Sem posição ou longe demais,
    # a vaga dele não é oferecida e a página explica por quê.
    tem_posicao  = params[:latitude].present? && params[:longitude].present?
    fora_do_raio = tem_posicao && (dist_exata.nil? || dist_exata > RelevanciaLastMinute::RAIO_KM)
    lm_possivel  = cw.services.any?(&:last_minute?)
    ofertas = ofertas_hora_off(cw, com_last_minute: tem_posicao && !fora_do_raio && !pausado)
    # Oferta de Hora Off dentro da pausa não é agendável: sai da vitrine.
    ofertas = ofertas.reject { |_, o| cw.pausado_para?(Time.zone.parse(o[:slot]), now_sp) } if pausado

    {
      id:                cw.id,
      name:              cw.name,
      logo_url:          cw.logo_url,
      capa_url:          cw.capa_url,
      cor_marca:         cw.cor_marca,
      address:           cw.address,
      route_address:     cw.endereco_rota,
      favorited:         favorited,
      cep:               cw.cep,
      logradouro:        cw.logradouro,
      numero:            cw.numero,
      bairro:            cw.bairro,
      cidade:            cw.cidade,
      uf:                cw.uf,
      city:              cw.cidade,
      state:             cw.uf,
      lat:               cw.latitude,
      lng:               cw.longitude,
      latitude:          cw.latitude,
      longitude:         cw.longitude,
      distance_km:       dist,
      capacity_per_slot: cw.capacity_per_slot,
      # A capacidade é por dia da semana: a página mostra a de hoje, a mesma
      # que a grade de horários usa. O número geral divergia do painel do dono.
      capacity_today:    cw.capacity_for(now_sp.to_date),
      rating_avg:         rating_avg,
      reviews_count:      reviews_count,
      open_now:           open_now,
      pausado:            pausado,
      pausado_ate:        (cw.paused_until.in_time_zone("America/Sao_Paulo").strftime("%H:%M") if pausado),
      next_slot_minutes:  next_slot_minutes,
      # Elegível pro Last Minute: aberto agora + vende lavagem. Frontend usa
      # pra liberar slots disponivel_only como link pro fluxo Disponível.
      # Mesma regra da listagem (Service.last_minute) — antes era duração
      # curta, e um lava-rápido só de polimento entrava por engano.
      disponivel_eligible: open_now && !pausado && lm_possivel && tem_posicao && !fora_do_raio,
      # Teria Last Minute, mas o cliente está longe ou sem localização: a
      # página explica (e, sem localização, oferece ativar).
      lm_fora_do_raio:     !!(open_now && lm_possivel && fora_do_raio),
      lm_sem_localizacao:  !!(open_now && lm_possivel && !tem_posicao),
      lm_raio_km:          RelevanciaLastMinute::RAIO_KM.to_i,
      # Programa de fidelidade ativo (selo na página do lava-rápido). Com
      # cliente logado, já vem o cartão dele (quantas visitas tem ali).
      loyalty:           (lp = cw.loyalty_program)&.active? ?
                           lp.cartao_para(user_signed_in? && current_user.client? ? current_user : nil)
                             .merge(reward_description: lp.premio) : nil, # a tela já diz "a cada N visitas"
      reviews:           Review.where(car_wash_id: cw.id)
                               .order(created_at: :desc)
                               .limit(20)
                               .includes(:user, appointment: :service)
                               .map { |r|
                                 {
                                   id:         r.id,
                                   rating:     r.rating,
                                   comment:    r.comment.to_s,
                                   tags:       r.tags_list,
                                   author:     r.user&.display_name || "Cliente",
                                   service:    r.appointment&.service&.title,
                                   created_at: r.created_at.iso8601,
                                 }
                               },
      rating_dist:       (1..5).to_h { |n| [n, rating_dist[n].to_i] },
      hora_off:          !!cw.hora_off_enabled,
      tag_counts:        tag_counts.map { |tag, n| { tag: tag, count: n } },
      operating_hours: (cw.operating_hours || []).order(:day_of_week).map { |oh|
        {
          id:          oh.id,
          day_of_week: oh.day_of_week,
          opens_at:    oh.opens_at&.strftime('%H:%M'),
          closes_at:   oh.closes_at&.strftime('%H:%M')
        }
      },
      services: (cw.services || []).order(:title).map { |s|
        {
          id:          s.id,
          title:       s.title,
          category:    s.category,
          description: s.description,
          price:       s.price.to_f,
          duration:    s.duration,
          last_minute_pct:   s.last_minute_pct,
          last_minute_price: s.preco_last_minute,
          hora_off_oferta:   ofertas[s.id]
        }
      }
    }
  end

  # A melhor oferta da Hora Off de cada serviço, { service_id => oferta }.
  # A página mostra o preço junto do horário em que ele vale e, ao tocar,
  # abre o agendamento já nele.
  private def ofertas_hora_off(cw, com_last_minute: true)
    return {} unless cw.hora_off_enabled

    agora  = Time.current.in_time_zone("America/Sao_Paulo")
    motor  = PrecoDinamico.new(cw, agora: agora)
    janela = PrecoDinamico::ESCADA.map(&:first).max + 3.hours
    Appointment.with_preloaded_occupancy([cw.id], from: agora - 1.minute, to: agora + janela) do
      cw.services.each_with_object({}) do |s, h|
        o = motor.melhor_oferta(s, com_last_minute: com_last_minute)
        h[s.id] = oferta_json(o) if o
      end
    end
  end

  private def oferta_json(o)
    { preco: o[:preco], tabela: o[:tabela], slot: o[:slot].iso8601, service_id: o[:service_id],
      last_minute: o[:last_minute] }.compact
  end

  def new
    @car_wash = CarWash.new
  end

  def edit
  end

  def create
    @car_wash      = CarWash.new(car_wash_params)
    @car_wash.user = current_user
    if @car_wash.save
      redirect_to @car_wash, notice: "Lava-rápido criado com sucesso!"
    else
      render :new, status: :unprocessable_entity
    end
  end

  # A tela Gerenciar fala JSON (mesmo modelo de estado do app: edita tudo
  # localmente e salva de uma vez). O HTML continua respondendo pra quem
  # chegar por um form antigo.
  def update
    update_params = car_wash_params

    if current_user.attendant?
      # Só o que mudou vai pro dono aprovar (PendingChange.para_car_wash).
      pedido = PendingChange.para_car_wash(@car_wash, update_params)
      unless pedido
        message = "Nada mudou: não há o que enviar pro dono."
        respond_to do |format|
          format.html { redirect_to manage_car_wash_path(@car_wash), notice: message }
          format.json { render json: { ok: false, error: message }, status: :unprocessable_entity }
        end
        return
      end
      PendingChange.create!(
        car_wash:    @car_wash,
        attendant:   current_user,
        change_type: "manage_car_wash",
        status:      "pending",
        description: pedido[:description],
        payload:     pedido[:payload].to_json
        )

      message = "Alterações enviadas para aprovação do proprietário."
      respond_to do |format|
        format.html { redirect_to manage_car_wash_path(@car_wash), notice: "✅ #{message}" }
        format.json { render json: { ok: true, pending: true, message: message } }
      end
      return
    end

    if update_params[:operating_hours_attributes].present?
      seen_days = []
      update_params[:operating_hours_attributes].each do |_, attrs|
        next if attrs[:_destroy] == "1"
        day = attrs[:day_of_week].to_i
        if seen_days.include?(day)
          @car_wash.errors.add(:base, "Dia da semana já adicionado: #{OperatingHour.new(day_of_week: day).day_of_week_name}")
          respond_to do |format|
            format.html { render :manage, status: :unprocessable_entity }
            format.json { render json: { error: @car_wash.errors.full_messages.join(", ") }, status: :unprocessable_entity }
          end
          return
        end
        seen_days << day
      end
    end

    if @car_wash.update(update_params)
      respond_to do |format|
        format.html { redirect_to manage_car_wash_path(@car_wash), notice: "Lava-rápido atualizado com sucesso!" }
        format.json { render json: { ok: true, car_wash: manage_payload(@car_wash.reload) } }
      end
    else
      respond_to do |format|
        format.html do
          @car_wash.operating_hours.build if @car_wash.operating_hours.empty?
          @car_wash.services.build if @car_wash.services.empty?
          render :manage, status: :unprocessable_entity
        end
        format.json { render json: { error: @car_wash.errors.full_messages.join(", ") }, status: :unprocessable_entity }
      end
    end
  end

  def destroy
    @car_wash.destroy
    redirect_to root_path, notice: "Lava-rápido excluído com sucesso!"
  end

  def manage
    @is_attendant = current_user.attendant?
    @manage_data  = manage_payload(@car_wash)
    @closures     = @car_wash.car_wash_closures.upcoming_or_active.map { |c| closure_payload(c) }
  end

  def available_times
    lock_minutes = 45
    Timeout.timeout(5) do
      begin
        date = Date.parse(params[:date])
      rescue ArgumentError, TypeError
        render json: [], status: :bad_request and return
      end
      # Serviço DESTA loja; a duração é a do serviço, não a que o cliente
      # manda (o parâmetro duration fica aceito só por compatibilidade).
      service = @car_wash.services.find_by(id: params[:service_id])
      render json: [], status: :not_found and return unless service

      duration          = service.duration.to_i
      capacity_per_slot = @car_wash.capacity_for(date)

      # Dia que já passou ou serviço sem duração: não há horário a oferecer.
      if duration <= 0 || date < Time.current.in_time_zone("America/Sao_Paulo").to_date
        render json: [] and return
      end

      operating_hour = @car_wash.operating_hours.find_by(day_of_week: date.wday)
      unless operating_hour
        render json: [] and return
      end

      opens_at_min  = (operating_hour.opens_at.hour  * 60) + operating_hour.opens_at.min
      closes_at_min = (operating_hour.closes_at.hour * 60) + operating_hour.closes_at.min

      now            = Time.current.in_time_zone("America/Sao_Paulo")
      now_minutes    = now.hour * 60 + now.min
      is_today       = date == Date.current
      # A trava conta os segundos, como o checkout: às 18:45:30 o 19:30 está a
      # 44,5 min e já não é oferecido. Contando só hora e minuto ele aparecia e
      # o checkout recusava no fim do fluxo.
      lock_threshold = (now.seconds_since_midnight / 60.0).ceil + lock_minutes

      # ── Grade fixa de 30 em 30, ancorada no RELÓGIO ────────────────────
      #
      # Antes ela andava de `duration` em `duration` a partir da abertura, e o
      # resultado era uma lista diferente por serviço: 20:30/21:00 na Lavagem
      # Simples e 20:45/21:30 na Completa, no mesmo lava-rápido. O cliente não
      # consegue comparar, e a irregularidade lê como erro.
      #
      # A grade não é o mecanismo de capacidade — quem confere se o serviço
      # cabe é a checagem de ocupação abaixo, que usa a duração INTEIRA e não
      # se importa com o passo. A grade só decide quais horários oferecer, e
      # isso é apresentação: gente pensa e fala em 20:30, não em 20:45.
      #
      # Ancorada no relógio e não na abertura porque a vaga de Last Minute é
      # sempre uma marca de 30 do relógio. Grades com âncoras diferentes foi
      # exatamente o que fez a Lavagem Completa nunca mostrar o horário de
      # última hora. Custa zero aqui: todo opens_at/closes_at do banco cai em
      # minuto 0 ou 59.
      passo  = CarWash::PASSO_LAST_MINUTE
      inicio = (opens_at_min / passo.to_f).ceil * passo
      inicio = [inicio, (now_minutes / passo.to_f).ceil * passo].max if is_today

      # Ocupação do dia inteiro numa consulta só; cada horário é conferido
      # pelo PICO de carros simultâneos na janela do serviço, a mesma conta
      # do create e da validação do model (Appointment.peak_concurrency_during).
      # Antes a grade contava qualquer sobreposição, com o fim "de tabela" de
      # cada serviço, e o create usava outra conta: um oferecia o que o outro
      # negava.
      dia_ini = date.in_time_zone("America/Sao_Paulo").beginning_of_day
      dia_fim = dia_ini + 1.day + duration.minutes

      Appointment.with_preloaded_occupancy([@car_wash.id], from: dia_ini, to: dia_fim) do
        available = []
        current   = inicio
        # Cada horário com o seu preço (Hora Off / Hora Pico). Sem as duas
        # ligadas, sai a tabela, como antes.
        precos    = PrecoDinamico.new(@car_wash, agora: now)

        while current + duration <= closes_at_min
          # Horário dentro da janela de pausa não é oferecido: o create vai
          # recusar, e listar o que o checkout nega é o defeito que esta base
          # já corrigiu cinco vezes.
          inicio_slot = Time.zone.local(date.year, date.month, date.day, current / 60, current % 60)
          pausado     = @car_wash.pausado_para?(inicio_slot)
          overlapping = Appointment.peak_concurrency_during(
            car_wash: @car_wash, start_at: inicio_slot, end_at: inicio_slot + duration.minutes
          )

          # Dentro da trava de 45 minutos não há agendamento normal. O que
          # existe ali é a vaga de Last Minute, e ela entra depois, por fora
          # desta grade. Slot travado aqui viraria botão que não leva a lugar
          # nenhum, o que é pior que ausência.
          if overlapping < capacity_per_slot && !pausado && !(is_today && current < lock_threshold)
            available << {
              time:            format("%02d:%02d", current / 60, current % 60),
              disponivel_only: false,
              price:           precos.para(service, inicio_slot).preco
            }
          end

          current += passo
        end

        # ── A vaga de Last Minute ────────────────────────────────────────
        #
        # Com a grade ancorada no relógio ela quase sempre já está na lista
        # acima. Quase: a varredura conta SOBREPOSIÇÃO de agendamentos, e a
        # vaga é decidida por PICO DE CONCORRÊNCIA — a contagem trata como
        # simultâneos dois serviços que só se encostam, então é mais dura e pode
        # derrubar um horário que a outra aprova. Enquanto as duas semânticas
        # convivem na base, esta inserção é a rede que impede a divergência de
        # esconder de novo a vaga de última hora.
        #
        # Só entra se o serviço for de fato vendido no Last Minute (é produto de
        # lavagem, não de polimento) e se couber na vaga pela duração inteira.
        if is_today && service.last_minute?
          lm = @car_wash.last_minute_slot(now, service)
          if lm && lm.to_date == date
            hhmm = lm.strftime("%H:%M")
            unless available.any? { |a| a[:time] == hhmm }
              available << { time: hhmm, disponivel_only: true, price: precos.para(service, lm, last_minute: true).preco }
            end
          end
        end

        available.sort_by! { |a| a[:time] }

        render json: available
      end # with_preloaded_occupancy
      end
    rescue Timeout::Error
      render json: [], status: :request_timeout
    rescue => e
      Rails.logger.error("[available_times] Erro: #{e.message}\n#{e.backtrace.first(3).join("\n")}")
      render json: [], status: :internal_server_error
    end

    private

    # Loja desativada ou ainda em configuração só existe pra quem é dela (dono, atendente) e pro
    # admin; pro resto é 404, como se não existisse.
    def set_car_wash
      @car_wash = CarWash.find(params[:id] || params[:car_wash_id])
      return if @car_wash.active? && !@car_wash.em_configuracao?
      return if current_user && (current_user.admin? || @car_wash.user_id == current_user.id ||
                                 (current_user.attendant? && current_car_wash&.id == @car_wash.id))
      raise ActiveRecord::RecordNotFound
    end

    # ── Helpers de disponibilidade pro endpoint show ──────────────────────
    def open_at_time?(operating_hour, time)
      return false unless operating_hour&.opens_at && operating_hour&.closes_at
      mins = time.hour * 60 + time.min
      opens  = operating_hour.opens_at.hour  * 60 + operating_hour.opens_at.min
      closes = operating_hour.closes_at.hour * 60 + operating_hour.closes_at.min
      mins >= opens && mins <= closes
    end

    # Retorna minutos até a próxima vaga disponível.
    # 0   = vaga agora; nil = sem vaga em até 7 dias ou nunca abre.
    # Usa duração padrão de 30 min e checa capacity vs appointments
    # existentes — espelha a lógica de available_times.
    def next_available_slot_minutes(car_wash, now)
      duration = 30

      # Itera dia a dia (hoje, amanhã...) até 7 dias.
      (0..7).each do |days_ahead|
        date = (now + days_ahead.days).to_date
        oh   = car_wash.operating_hours.find_by(day_of_week: date.wday)
        next unless oh&.opens_at && oh&.closes_at

        # Dentro do loop: a varredura cruza dias e cada um tem a sua capacidade.
        capacity = car_wash.capacity_for(date)

        opens_min  = oh.opens_at.hour  * 60 + oh.opens_at.min
        closes_min = oh.closes_at.hour * 60 + oh.closes_at.min

        # No dia 0 começa do slot a partir de agora; nos seguintes,
        # da abertura.
        if days_ahead == 0
          now_min      = now.hour * 60 + now.min
          if now_min >= closes_min
            next  # já fechou hoje, próximo dia
          end
          slots_passed = ((now_min - opens_min).to_f / duration).ceil
          start_min    = [opens_min, opens_min + slots_passed * duration].max
        else
          start_min = opens_min
        end

        next if start_min + duration > closes_min

        appts = car_wash.appointments
                  .occupying_capacity
                  .joins(:service)
                  .where(scheduled_at: date.in_time_zone("America/Sao_Paulo").all_day) # dia de Brasília (DATE() dava o dia em UTC)
                  .pluck("appointments.scheduled_at, services.duration")

        occupied = appts.map { |sa, d|
          s_local = sa.in_time_zone("America/Sao_Paulo")
          s = s_local.hour * 60 + s_local.min
          d.to_i > 0 ? { begin: s, end: s + d.to_i } : nil
        }.compact

        current = start_min
        while current + duration <= closes_min
          time_end    = current + duration
          overlapping = occupied.count { |i| current < i[:end] && time_end > i[:begin] }
          if overlapping < capacity
            slot_at = ActiveSupport::TimeZone["America/Sao_Paulo"].local(
              date.year, date.month, date.day, current / 60, current % 60, 0
            )
            return ((slot_at - now) / 60).to_i.clamp(0, 7 * 24 * 60)
          end
          current += duration
        end
      end

      nil
    rescue => e
      Rails.logger.warn("[next_available_slot] erro: #{e.message}")
      nil
    end

    # Atendente só passa pro lava-rápido ao qual está vinculado — antes passava
    # pra qualquer id e conseguia abrir pedido de alteração em loja alheia.
    def ensure_dono_da_loja
      return if current_user.owner? && @car_wash.user_id == current_user.id
      respond_to do |format|
        format.html { redirect_to root_path, alert: "Acesso não autorizado." }
        format.json { render json: { error: "Acesso não autorizado." }, status: :forbidden }
      end
    end

    def ensure_parceiro
      return if current_user.owner? || current_user.admin?
      msg = "Cadastrar um lava-rápido é para contas de parceiro. Fale com a Loov pelo Suporte para virar parceiro."
      respond_to do |format|
        format.html { redirect_to root_path, alert: msg }
        format.json { render json: { error: msg }, status: :forbidden }
      end
    end

    def ensure_owner
      return if current_user.owner? && @car_wash.user == current_user
      return if current_user.attendant? && current_car_wash&.id == @car_wash.id
      respond_to do |format|
        format.html { redirect_to root_path, alert: "Acesso não autorizado." }
        format.json { render json: { error: "Acesso não autorizado." }, status: :forbidden }
      end
    end

    # Mesmo formato do GET /owner/car_wash do app, mas do lava-rápido da URL
    # (o endpoint do app usa o vinculado, e dono com mais de uma loja edita
    # pela URL aqui no site).
    def manage_payload(cw)
      {
        id:                cw.id,
        name:              cw.name,
        logo_url:          cw.logo_url,
        capa_url:          cw.capa_url,
        cep:               cw.cep,
        logradouro:        cw.logradouro,
        numero:            cw.numero,
        bairro:            cw.bairro,
        cidade:            cw.cidade,
        uf:                cw.uf,
        address:           cw.address,
        capacity_per_slot: cw.capacity_per_slot,
        has_coordinates:   cw.has_valid_coordinates?,
        latitude:          cw.latitude&.to_f,
        longitude:         cw.longitude&.to_f,
        operating_hours:   cw.operating_hours.order(:day_of_week).map { |oh|
          {
            id:                 oh.id,
            day_of_week:        oh.day_of_week,
            opens_at:           oh.opens_at&.strftime("%H:%M"),
            closes_at:          oh.closes_at&.strftime("%H:%M"),
            capacity:           oh.capacity,
            effective_capacity: oh.effective_capacity,
          }
        },
        services: cw.services.order(:title).map { |sv|
          {
            id:          sv.id,
            title:       sv.title,
            category:    sv.category,
            description: sv.description,
            price:       sv.price.to_f,
            duration:    sv.duration,
            last_minute_pct:   sv.last_minute_pct,
          }
        },
      }
    end

    def closure_payload(c)
      { id: c.id, period: c.display_period, reason: c.reason.to_s }
    end

    def ensure_owner_or_attendant
      if current_user.owner?
        redirect_to root_path, alert: "Acesso não autorizado." unless @car_wash.user == current_user
      elsif current_user.attendant?
        redirect_to root_path, alert: "Acesso não autorizado." unless current_car_wash&.id == @car_wash.id
      else
        redirect_to root_path, alert: "Acesso não autorizado."
      end
    end

    def car_wash_params
      params.require(:car_wash).permit(
        :name, :address, :cep, :logradouro, :numero, :bairro, :cidade, :uf,
        :latitude, :longitude, :capacity_per_slot,
        operating_hours_attributes: [:id, :day_of_week, :opens_at, :closes_at, :capacity, :_destroy],
        services_attributes: [:id, :title, :description, :price, :duration, :category, :last_minute_pct, :_destroy]
        )
    end
  end
