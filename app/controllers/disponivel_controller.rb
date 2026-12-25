class DisponivelController < ApplicationController
  # CSRF dispensado só pro app (login no cabeçalho Authorization, que um site
  # de terceiros não consegue mandar). O site manda o token do formulário.
  skip_before_action :verify_authenticity_token, if: -> { request.authorization.to_s.start_with?("Bearer ") }
  before_action :authenticate_user!, except: [:index]
  before_action :expire_stale_acceptances!

  # GET /disponivel
  def index
    @lat = params[:latitude].presence&.to_f
    @lon = params[:longitude].presence&.to_f

    # Sem posição não há Last Minute: a reserva exige estar a até 5 km, e
    # sem ela a lista vinha com todos os abertos, de qualquer distância e
    # sem distância no card (que depois seriam recusados na reserva).
    if request.format.json? && !(@lat && @lon)
      return render json: []
    end

    window_start = Time.current
    today_dow    = Date.current.wday
    now_seconds  = Time.current.seconds_since_midnight.to_i

    open_car_wash_ids = OperatingHour
    .where(day_of_week: today_dow)
    .select { |oh|
      opens_sec  = oh.opens_at.seconds_since_midnight.to_i  rescue 0
      closes_sec = oh.closes_at.seconds_since_midnight.to_i rescue 86400
      now_seconds >= opens_sec && now_seconds <= closes_sec
    }
    .map(&:car_wash_id).uniq

    car_washes_scope = CarWash.no_ar.where(id: open_car_wash_ids).distinct # só pronto e ativo
    car_washes_scope = car_washes_scope.near([@lat, @lon], RelevanciaLastMinute::RAIO_KM, units: :km) if @lat && @lon

    # Exclui lava-rápidos com fechamento ativo cobrindo HOJE (férias,
    # feriado, manutenção). Sub-query mais eficiente que ruby filter.
    today          = Date.current
    closed_ids_now = CarWashClosure
      .where("start_date <= ? AND end_date >= ?", today, today)
      .pluck(:car_wash_id)
    car_washes_scope = car_washes_scope.where.not(id: closed_ids_now) if closed_ids_now.any?

    # Filtro por car_wash específico — usado pelo BookingScreen quando o
    # cliente clica num slot disponivel_only e quer ir direto pro Last
    # Minute desse lava-rápido.
    if params[:car_wash_id].present?
      car_washes_scope = car_washes_scope.where(id: params[:car_wash_id])
    end

    # Dedup em Ruby como rede de segurança — geocoder .near pode adicionar
    # JOINs que fazem o mesmo car_wash aparecer mais de uma vez no .each.
    raw_car_washes    = car_washes_scope.to_a
    dedup_car_washes  = raw_car_washes.uniq(&:id)
    if raw_car_washes.size != dedup_car_washes.size
      Rails.logger.warn("[Disponivel#index] duplicata detectada: raw=#{raw_car_washes.size} dedup=#{dedup_car_washes.size} ids=#{raw_car_washes.map(&:id)}")
    end

    @available_slots = []

    # Tudo o que o laço abaixo consulta, carregado de uma vez pra todas as
    # lojas: horários de funcionamento, lavagens e ocupação. Antes eram ~120
    # consultas por carregamento (algumas por loja, uma de cada vez); agora
    # são poucas, e o Last Minute aparece bem mais rápido na home.
    ActiveRecord::Associations::Preloader.new(records: dedup_car_washes, associations: :operating_hours).call
    cw_ids = dedup_car_washes.map(&:id)
    services_by_cw = Service.last_minute.where(car_wash_id: cw_ids).order(:price).group_by(&:car_wash_id)
    max_duration = services_by_cw.values.flatten.map { |svc| svc.duration.to_i }.max.to_i
    occupancy_until = window_start + CarWash::JANELA_LAST_MINUTE + CarWash::PASSO_LAST_MINUTE.minutes +
                      [max_duration, CarWash::PASSO_LAST_MINUTE].max.minutes

    Appointment.with_preloaded_occupancy(cw_ids, from: window_start - 1.minute, to: occupancy_until) do
    dedup_car_washes.each do |cw|
      # Last Minute é um produto de LAVAGEM: oferece todas as lavagens do
      # estabelecimento e nenhum outro tipo de serviço (polimento, higienização
      # etc.). Antes o corte era por duração (<= 60 min), o que escondia a
      # "Lavagem Completa" e fazia o cliente ver uma opção só, sem entender por
      # quê — enquanto deixava passar serviços de outras categorias curtos.
      entry_services = services_by_cw[cw.id] || []
      next if entry_services.empty?

      slot = cw.last_minute_slot(window_start)
      next if slot.nil?

      # Não basta estar aberto e a marca existir: cada serviço precisa CABER
      # nela. Cabe antes do fechamento — fecha 23:30, são 23:18 e a lavagem
      # mais curta é de 60 min? não há o que oferecer — e tem capacidade pela
      # duração INTEIRA, que é o que o checkout cobra. Sem os dois, a lista
      # promete um horário que o backend nega no fim do fluxo.

      fitting = entry_services.select { |s| cw.last_minute_cabe?(slot, s) }
      next if fitting.empty?

      distance_km = (@lat && @lon && cw.has_valid_coordinates?) ?
        cw.distance_to([@lat, @lon], :km).round(2) : nil

      # Preço do Last Minute de cada lavagem nesta vaga (Hora Off / Hora Pico,
      # ou o ajuste em % de antes, com as duas desligadas).
      precos = PrecoDinamico.new(cw, agora: window_start)
      preco_de = fitting.to_h { |s| [s.id, precos.para(s, slot, last_minute: true)] }

      @available_slots << {
        car_wash:    cw,
        services:    fitting,
        slots:       [slot],
        precos:      preco_de,
        min_price:   preco_de.values.map(&:preco).min,
        distance_km: distance_km
      }
    end
    end

    # Belt-and-suspenders: dedup final pelo id do car_wash
    @available_slots.uniq! { |s| s[:car_wash].id }

    # Batch de rating pra evitar N+1 quando renderizar cards do
    # Last Minute no mobile (que agora mostra ⭐ no canto superior).
    slot_cw_ids = @available_slots.map { |s| s[:car_wash].id }
    rating_map = Review.where(car_wash_id: slot_cw_ids)
                       .group(:car_wash_id)
                       .pluck(:car_wash_id, Arel.sql("AVG(rating)"), Arel.sql("COUNT(*)"))
                       .each_with_object({}) { |(id, avg, count), h|
                         h[id] = { avg: avg.to_f.round(1), count: count.to_i }
                       }

    # Batch dos favoritos do cliente logado — index é opcional-auth
    # (skip authenticate_user!), então current_user pode ser nil.
    # O card do Last Minute mostra um marcador cinza pros favoritados.
    favorite_ids = current_user ?
      current_user.favorite_car_washes.where(car_wash_id: slot_cw_ids).pluck(:car_wash_id).to_set :
      Set.new

    # Ordem "Relevância": distância, preço do horário, avaliação, favorito e
    # lavagens oferecidas, cada um com seu peso (RelevanciaLastMinute).
    @available_slots = RelevanciaLastMinute.new(
      @available_slots, avaliacoes: rating_map, favoritos: favorite_ids, usuario: current_user
    ).ordenar

    respond_to do |format|
      format.html
      format.json do
        render json: @available_slots.map { |s|
          cw = s[:car_wash]
          r  = rating_map[cw.id] || { avg: 0.0, count: 0 }
          {
            car_wash: {
              id:            cw.id,
              name:          cw.name,
              logo_url:      cw.logo_url,
              address:       cw.address,
              logradouro:    cw.logradouro,
              numero:        cw.numero,
              bairro:        cw.bairro,
              cidade:        cw.cidade,
              route_address: cw.endereco_rota,
              uf:            cw.uf,
              latitude:      cw.latitude,
              longitude:     cw.longitude,
              distance_km:   s[:distance_km],
              rating_avg:    r[:avg],
              reviews_count: r[:count],
              favorited:     favorite_ids.include?(cw.id)
            },
            services:  s[:services].map { |svc|
              {
                id:          svc.id,
                title:       svc.title,
                price:       s[:precos][svc.id].preco,
                # Preço do agendamento comum, pra tela mostrar o desconto
                # (riscado) quando o Last Minute sai mais barato.
                regular_price: svc.price.to_f,
                # Selo Hora Off no card. A Hora Pico nunca é dita ao cliente:
                # ele vê só o preço.
                hora_off:    s[:precos][svc.id].tipo == "off",
                duration:    svc.duration,
                category:    svc.category,
                description: svc.description
              }
            },
            slots:     s[:slots].map(&:iso8601),
            min_price: s[:min_price].to_f
          }
        }
      end
    end
  end

  # GET /disponivel/checkout
  # Mostra o resumo da reserva.
  # A verificação de cartão acontece apenas no POST /disponivel (create).
  def checkout
    @car_wash = CarWash.no_ar.find(params[:car_wash_id])
    @service  = @car_wash.services.find(params[:service_id])
    @slot     = Time.zone.parse(params[:slot])

    # Mesma definição que monta a lista — se divergir, o cliente escolhe algo
    # que aparecia e aqui leva um "indisponível" que não faz sentido pra ele.
    unless last_minute_services(@car_wash).exists?(id: @service.id)
      redirect_to disponivel_index_path, alert: "Serviço indisponível na aba Disponíveis."
      return
    end

    if @slot < Time.current.in_time_zone("America/Sao_Paulo")
      redirect_to disponivel_index_path, alert: "Este horário já passou."
      return
    end

    unless slot_available?(@car_wash, @slot, @service)
      redirect_to disponivel_index_path, alert: "Este horário acabou de ser ocupado."
      return
    end

    @preco       = PrecoDinamico.new(@car_wash).para(@service, @slot, last_minute: true)
    @total_price = @preco.preco
    # Vale de fidelidade do cliente neste lava-rápido (entra sozinho).
    @vale        = LoyaltyReward.disponivel_para(current_user, @car_wash)
    @preco_cheio = @total_price
    @desconto    = @vale ? @vale.desconto_para(@service, @total_price) : 0
    @total_price = (@total_price - @desconto).round(2)
    @prepayment  = (@total_price * Appointment::PREPAYMENT_PCT).round(2)
    @prepayment  = 0 if @prepayment < Appointment::PREPAGO_MINIMO
    @remaining   = (@total_price - @prepayment).round(2)
    @has_card    = current_user.has_payment_method?
    @card_display = current_user.card_display

  rescue ActiveRecord::RecordNotFound
    redirect_to disponivel_index_path, alert: "Lava-rápido ou serviço não encontrado."
  end

  # POST /disponivel
  #
  # Site e app: a reserva exige cartão e pré-autoriza 35% do serviço (o
  # PREPAYMENT_PCT) no momento do pedido: o valor fica reservado no cartão,
  # vira cobrança quando o dono aceita (Appointment#accept!) e é liberado se
  # ele recusa, se o tempo de aceite acaba ou se o cliente desiste. Os 65%
  # restantes são pagos no lava-rápido.
  def create
    log_tag = "[Disponivel#create]"
    Rails.logger.info("#{log_tag} IN user_id=#{current_user&.id} params=#{params.permit(:car_wash_id, :service_id, :slot).to_h.inspect}")

    # Last Minute só pra quem está no raio dele (RelevanciaLastMinute::RAIO_KM),
    # e pra saber isso o cliente precisa mandar onde está. Conferido aqui, e
    # não só nas telas: vale também pra uma versão antiga do app.
    lat = params[:latitude].presence&.to_f
    lng = params[:longitude].presence&.to_f
    unless lat && lng
      Rails.logger.warn("#{log_tag} sem_localizacao user_id=#{current_user&.id}")
      render json: { error: "Ative a localização para reservar pelo Last Minute.", code: "location_required" },
             status: :unprocessable_entity
      return
    end
    alvo = CarWash.no_ar.find(params[:car_wash_id]) # desativado ou sem terminar o cadastro: 404
    if !alvo.has_valid_coordinates? || alvo.distance_to([lat, lng], :km) > RelevanciaLastMinute::RAIO_KM
      Rails.logger.warn("#{log_tag} fora_do_raio car_wash_id=#{alvo.id}")
      render json: { error: "Fora do raio do Last Minute: ele vale para lava-rápidos a até #{RelevanciaLastMinute::RAIO_KM.to_i} km de você.",
                     code: "out_of_range" }, status: :unprocessable_entity
      return
    end

    # Pix: nada é pago agora; o código só sai depois do aceite do dono.
    pix = params[:pagamento].to_s == "pix"

    unless pix || current_user.has_payment_method?
      render json: {
        error: "Cadastre um cartão para reservar no Last Minute. Você paga #{(Appointment::PREPAYMENT_PCT * 100).round}% agora pra garantir a vaga.",
        code:  "card_required"
      }, status: :payment_required
      return
    end

    car_wash = CarWash.no_ar.find(params[:car_wash_id])
    service  = car_wash.services.find(params[:service_id])
    slot     = params[:slot].present? ? Time.zone.parse(params[:slot].to_s) : nil

    Rails.logger.info("#{log_tag} resolved car_wash_id=#{car_wash.id} service_id=#{service.id} slot=#{slot&.iso8601}")

    # Só se reserva a vaga que o Last Minute oferece AGORA. Uma tela parada
    # (aba aberta desde o almoço) manda o horário que viu; sem esta conta o
    # servidor aceitava um horário que já tinha passado, e o dono conseguia
    # aceitar.
    # A lista calcula a vaga sem serviço e a página do lava-rápido com ele;
    # as duas são ofertas válidas do momento.
    agora   = Time.current
    ofertas = [car_wash.last_minute_slot(agora), car_wash.last_minute_slot(agora, service)].compact
    oferta  = ofertas.first
    if slot.nil? || !ofertas.include?(slot)
      Rails.logger.warn("#{log_tag} slot_gone car_wash_id=#{car_wash.id} slot=#{slot&.iso8601} oferta=#{oferta&.iso8601}")
      render json: { error: "Esse horário não está mais no Last Minute. Atualizamos as vagas: escolha de novo.", code: "slot_gone" },
             status: :unprocessable_entity
      return
    end

    appointment   = nil
    slot_taken    = false
    save_error    = nil
    ja_ativo      = nil

    # Transação + row-level lock na car_wash serializa todas as tentativas
    # de reserva concorrentes para o mesmo lava-rápido. Sem isso, dois
    # clientes clicando "Reservar" ao mesmo tempo poderiam passar pelo
    # slot_available? simultaneamente e ambos criar agendamento no mesmo
    # slot → overbooking.
    ActiveRecord::Base.transaction do
      # Trava o cliente e depois a loja (sempre nesta ordem). A do cliente
      # serializa os pedidos dele em lojas diferentes; a da loja, os pedidos
      # de todos os clientes nela.
      current_user.lock!
      car_wash.lock!

      # Um Last Minute em andamento por cliente. Duas abas na mesma vaga
      # criavam dois pedidos; pedir em várias lojas ao mesmo tempo deixava o
      # cliente com vários aceites (e várias reservas no cartão) pra uma ida.
      ja_ativo = current_user.appointments.disponivel.occupying_capacity
                             .where(status: %w[pending_acceptance awaiting_payment awaiting_pix])
                             .order(:created_at).last
      raise ActiveRecord::Rollback if ja_ativo

      unless slot_available?(car_wash, slot, service)
        slot_taken = true
        raise ActiveRecord::Rollback
      end

      # Cartão com valor a reservar: o pedido nasce esperando o banco e só
      # vira pending_acceptance (visível e aceitável pelo dono, com os 3 min
      # contando) depois que os 35% estão reservados. Antes ele nascia
      # pending_acceptance e o dono podia aceitar sem PaymentIntent, ou ver o
      # pedido com o relógio já gasto pelo tempo do Stripe.
      appointment = Appointment.new(
        user:                  current_user,
        car_wash:              car_wash,
        service:               service,
        scheduled_at:          slot,
        status:                "pending_acceptance",
        appointment_type:      "disponivel",
        acceptance_expires_at: Time.current + Appointment::ACCEPTANCE_TTL,
        metodo_pagamento:      pix ? "pix" : "cartao"
      )
      # Outro carro do cliente: só os cadastrados. Sem placa, vai o principal.
      if (outro = current_user.user_vehicles.find_by(plate: User.normalizar_placa(params[:vehicle_plate])))
        appointment.vehicle_plate = outro.plate
        appointment.vehicle_model = outro.model
      end
      # Preço do Last Minute congelado na reserva: se o dono mudar depois, o
      # cliente paga o que viu. Vem do mesmo cálculo que montou a lista.
      preco = PrecoDinamico.new(car_wash).para(service, slot, last_minute: true)
      appointment.aplicar_preco(preco)
      # Vale de fidelidade também vale no Last Minute, sobre o preço dele. O
      # sinal e a comissão saem do valor com desconto; se o vale cobre quase
      # tudo, não há sinal (o Stripe não cobra abaixo de R$ 0,50).
      vale = usar_vale? ? appointment.aplicar_vale_disponivel(preco.preco) : nil
      # Valores informativos (pré-pagamento teórico, comissão) — úteis para DRE/relatórios
      appointment.calculate_disponivel_amounts!
      appointment.prepayment_amount = 0 if appointment.prepayment_amount.to_f < Appointment::PREPAGO_MINIMO
      if !pix && appointment.prepayment_amount.to_f >= Appointment::PREPAGO_MINIMO
        appointment.status = "awaiting_payment"
        appointment.acceptance_expires_at = Time.current + Appointment::PAYMENT_AUTH_TTL
      end

      unless appointment.save
        save_error = appointment.errors.full_messages.join(", ")
        raise ActiveRecord::Rollback
      end
      vale&.reservar!(appointment)
    end

    if ja_ativo
      mesmo = ja_ativo.car_wash_id == car_wash.id && ja_ativo.service_id == service.id && ja_ativo.scheduled_at == slot
      if mesmo && ja_ativo.status != "awaiting_payment"
        # A mesma vaga de novo (outra aba, retry): devolve o pedido que já
        # existe, sem nova reserva no cartão.
        Rails.logger.info("#{log_tag} repetido appointment_id=#{ja_ativo.id}")
        render json: request_payload(ja_ativo).merge(repeated: true)
      else
        Rails.logger.warn("#{log_tag} ja_tem_ativo appointment_id=#{ja_ativo.id}")
        render json: {
          error: "Você já tem um pedido Last Minute em andamento no #{ja_ativo.car_wash.name}. " \
                 "Espere a resposta ou cancele esse pedido antes de fazer outro.",
          code: "lm_ativo", appointment_id: ja_ativo.id
        }, status: :conflict
      end
      return
    end

    if slot_taken
      Rails.logger.warn("#{log_tag} slot_taken car_wash_id=#{car_wash.id} slot=#{slot.iso8601}")
      render json: { error: "Este horário acabou de ser ocupado. Escolha outro." }, status: :unprocessable_entity
      return
    end

    if save_error
      Rails.logger.warn("#{log_tag} save_error car_wash_id=#{car_wash.id} slot=#{slot.iso8601} errors=#{save_error.inspect}")
      render json: { error: save_error }, status: :unprocessable_entity
      return
    end

    outcome, detail = pix ? [:ok] : authorize_prepayment!(appointment, log_tag)
    if outcome == :declined
      render json: { error: detail, code: "card_declined" }, status: :payment_required
      return
    end
    if outcome == :action
      # Banco pediu 3DS: a vaga fica segura por PAYMENT_AUTH_TTL enquanto o
      # cliente confirma (navegador no site,
      # tela do Stripe no app). O dono só fica sabendo depois.
      Rails.logger.info("#{log_tag} requires_action appointment_id=#{appointment.id}")
      begin
        ExpireDisponivelAcceptanceJob.set(wait: Appointment::PAYMENT_AUTH_TTL).perform_later(appointment.id)
      rescue => job_err
        Rails.logger.warn("#{log_tag} falha ao enfileirar expiração do 3DS: #{job_err.message}")
      end
      render json: {
        ok:              true,
        requires_action: true,
        appointment_id:  appointment.id,
        client_secret:   detail,
        # O app inicializa o Stripe com esta chave pra abrir a confirmação.
        publishable_key: ENV["STRIPE_PUBLISHABLE_KEY"].presence || Rails.application.credentials.dig(:stripe, :publishable_key),
        prepayment:      appointment.prepayment_amount.to_f
      }
      return
    end

    Rails.logger.info("#{log_tag} OK appointment_id=#{appointment.id}")
    start_acceptance!(appointment, log_tag)
    render json: request_payload(appointment)

  rescue ActiveRecord::RecordNotFound => e
    Rails.logger.warn("#{log_tag} not_found user_id=#{current_user&.id} car_wash_id=#{params[:car_wash_id].inspect} service_id=#{params[:service_id].inspect} msg=#{e.message}")
    render json: { error: "Lava-rápido ou serviço não encontrado." }, status: :not_found
  rescue => e
    Rails.logger.error("#{log_tag} error #{e.class}: #{e.message}\n#{e.backtrace&.first(8)&.join("\n")}")
    render json: {
      error: e.message,
      trace: e.backtrace&.first(3)
    }, status: :internal_server_error
  end

  # POST /disponivel/:id/authorized
  #
  # O navegador chama depois que o cliente confirmou no banco (3DS). Não
  # confia no navegador: pergunta ao Stripe se o valor está mesmo reservado.
  # Só aí o pedido vira pending_acceptance, o dono é avisado e os 3 min de
  # aceite começam a contar — o tempo gasto no banco não sai do prazo dele.
  def authorized
    log_tag = "[Disponivel#authorized]"
    appointment = Appointment.find(params[:id])
    return render(json: { error: "Acesso negado." }, status: :forbidden) unless appointment.user_id == current_user.id

    # Segunda chamada (duplo clique, retry): devolve o estado já alcançado.
    return render(json: request_payload(appointment)) if appointment.status == "pending_acceptance"

    unless appointment.status == "awaiting_payment" && appointment.stripe_payment_intent_id.present?
      return render json: { error: "O tempo para confirmar no banco acabou e a vaga foi liberada.", code: "expired" },
                    status: :unprocessable_entity
    end

    # O banco confirmou depois do prazo: a vaga já não estava guardada (outro
    # cliente pode ter ficado com ela). Libera a reserva em vez de promover
    # por cima e lotar o horário.
    if appointment.acceptance_expired?
      appointment.expire!
      return render json: { error: "O tempo para confirmar no banco acabou e a vaga foi liberada. Nada foi cobrado.", code: "expired" },
                    status: :unprocessable_entity
    end

    intent = StripeService.new.retrieve(appointment.stripe_payment_intent_id)
    unless intent.status == "requires_capture"
      release_prepayment(appointment)
      appointment.update_columns(status: "cancelled", updated_at: Time.current)
      Rails.logger.warn("#{log_tag} intent #{intent.id} status=#{intent.status} appointment_id=#{appointment.id}")
      return render json: { error: "O banco não confirmou o pagamento. Nada foi cobrado; tente de novo ou use outro cartão.", code: "card_declined" },
                    status: :payment_required
    end

    # O banco pode levar minutos: se nesse meio-tempo o horário ficou perto
    # demais pro dono responder, a vaga não vale mais.
    if appointment.scheduled_at <= Time.current + Appointment::ACCEPTANCE_TTL
      release_prepayment(appointment)
      appointment.update_columns(status: "cancelled", updated_at: Time.current)
      Rails.logger.warn("#{log_tag} slot_gone appointment_id=#{appointment.id} scheduled_at=#{appointment.scheduled_at.iso8601}")
      return render json: { error: "O horário passou enquanto o banco confirmava. Nada foi cobrado; escolha outra vaga.", code: "slot_gone" },
                    status: :unprocessable_entity
    end

    promoted = false
    appointment.with_lock do
      if appointment.status == "awaiting_payment" && !appointment.acceptance_expired?
        appointment.update!(status: "pending_acceptance", acceptance_expires_at: Time.current + Appointment::ACCEPTANCE_TTL)
        promoted = true
      end
    end
    unless promoted || appointment.reload.status == "pending_acceptance"
      appointment.expire!
      return render json: { error: "O tempo para confirmar no banco acabou e a vaga foi liberada. Nada foi cobrado.", code: "expired" },
                    status: :unprocessable_entity
    end
    start_acceptance!(appointment, log_tag) if promoted
    Rails.logger.info("#{log_tag} OK appointment_id=#{appointment.id} promoted=#{promoted}")
    render json: request_payload(appointment.reload)
  rescue ActiveRecord::RecordNotFound
    render json: { error: "Reserva não encontrada." }, status: :not_found
  rescue Stripe::StripeError => e
    Rails.logger.error("#{log_tag} stripe_error #{e.class}: #{e.message}")
    render json: { error: "Não conseguimos confirmar com o banco agora. Tente de novo em instantes." }, status: :bad_gateway
  end

  # GET /disponivel/:id/confirmacao
  def confirmacao
    @appointment = Appointment.find(params[:id])
    redirect_to root_path, alert: "Acesso negado." unless @appointment.user == current_user
  end

  # POST /disponivel/:id/simular_pix — só com a chave de teste do Stripe.
  def simular_pix
    appointment = Appointment.find(params[:id])
    return render(json: { error: "Acesso negado." }, status: :forbidden) unless appointment.user_id == current_user.id
    return render(json: { error: "Só no modo de teste." }, status: :forbidden) unless StripeService.teste?
    if appointment.simular_pix_pago!
      render json: { ok: true }
    else
      render json: { error: "Não deu pra simular o pagamento agora." }, status: :unprocessable_entity
    end
  rescue ActiveRecord::RecordNotFound
    render json: { error: "Reserva não encontrada." }, status: :not_found
  end

  # PATCH /disponivel/:id/cancel
  # Cliente desiste da reserva antes do dono aceitar. Só permite enquanto o
  # status ainda é pending_acceptance — depois disso (confirmed/cancelled/
  # rejected) a transição não faz sentido e retorna 422.
  def cancel
    appointment = Appointment.find(params[:id])

    unless appointment.user_id == current_user.id
      render json: { error: "Acesso negado." }, status: :forbidden
      return
    end

    # Aceito há menos de 2 minutos: o cliente ainda pode desistir, com o
    # sinal devolvido inteiro (regra decidida em 18/12). Depois disso o Last
    # Minute não cancela pelo app.
    if appointment.status == "confirmed" && appointment.disponivel?
      estorno = appointment.desistir_apos_aceite!(por: current_user)
      if estorno
        valor = format("R$ %.2f", appointment.prepayment_amount.to_f).tr(".", ",")
        msg = case estorno
              when :ok then "Pedido cancelado. Os #{valor} do sinal voltam pro seu #{appointment.pix? ? 'Pix' : 'cartão'}; o prazo pra aparecer depende do banco (em geral até 10 dias úteis)."
              when :failed then "Pedido cancelado. O estorno automático dos #{valor} não foi concluído: a equipe Loov abriu um chamado e devolve manualmente. Acompanhe pelo Suporte."
              else "Pedido cancelado. Nada foi cobrado."
              end
        return render json: { ok: true, status: "cancelled", refund: estorno, message: msg }
      end
      return render json: {
        error: "O prazo de 2 minutos pra desistir acabou. O horário é seu: se não puder ir, o sinal fica com o lava-rápido.",
        code: "prazo_encerrado", status: appointment.status_para_cliente
      }, status: :unprocessable_entity
    end

    unless %w[pending_acceptance awaiting_payment awaiting_pix].include?(appointment.status)
      render json: {
        error: appointment.status == "confirmed" ? "O lava-rápido aceitou seu pedido antes do cancelamento. Ele está na sua Agenda." : "Esta reserva não pode mais ser cancelada.",
        status: appointment.status_para_cliente
      }, status: :unprocessable_entity
      return
    end

    # Condicional sob trava: se o dono aceitou no mesmo instante, o aceite
    # vale e o cliente é avisado, em vez de ficar cancelado com os 35%
    # capturados. O aviso ao dono (Pix aceito) sai de dentro do desistir!.
    unless appointment.desistir!
      appointment.reload
      return render json: {
        error: appointment.status == "confirmed" ? "O lava-rápido aceitou seu pedido antes do cancelamento. Ele está na sua Agenda." : "Esta reserva não pode mais ser cancelada.",
        status: appointment.status_para_cliente
      }, status: :unprocessable_entity
    end
    render json: { ok: true, status: "cancelled" }

  rescue ActiveRecord::RecordNotFound
    render json: { error: "Reserva não encontrada." }, status: :not_found
  rescue => e
    Rails.logger.error("Disponivel#cancel error: #{e.class}: #{e.message}")
    render json: { error: e.message }, status: :internal_server_error
  end

  # GET /disponivel/ativo (JSON)
  #
  # O pedido Last Minute em andamento do cliente, vindo do servidor. A tela de
  # espera (e a do Pix aceito) se reconstrói daqui ao recarregar, voltar,
  # trocar de aba ou reabrir o site. Antes ela dependia do sessionStorage,
  # apagado na primeira leitura: atualizar a página perdia o pedido, que
  # seguia vivo no servidor até expirar sem o cliente conseguir cancelar.
  def ativo
    a = current_user.appointments.disponivel
                    .where(status: %w[pending_acceptance awaiting_pix])
                    .where("acceptance_expires_at > ?", Time.current)
                    .includes(:car_wash, :service)
                    .order(:created_at).last
    render json: { pedido: a && pedido_para_espera(a) }
  end

  # GET /disponivel/:id (JSON polling)
  def show
    appointment = Appointment.find(params[:id])
    unless appointment.user == current_user
      render json: { error: "Acesso negado." }, status: :forbidden
      return
    end
    # Pix esperando: pergunta ao Stripe se já caiu (o webhook pode atrasar).
    appointment.conferir_pix! if appointment.awaiting_pix?
    render json: {
      status:        appointment.status_para_cliente,
      seconds_left:  appointment.seconds_until_expiry,
      # "Visto às 12:58": quando o pedido apareceu na tela do dono.
      seen_at:       appointment.acceptance_seen_at&.strftime("%H:%M"),
      car_wash_name: appointment.car_wash.name,
      service_name:  appointment.service.title,
      scheduled_at:  appointment.scheduled_at.strftime("%d/%m/%Y às %H:%M"),
      prepayment:    appointment.prepayment_amount,
      total:         appointment.effective_price,
      # "Adicionar à agenda" da tela de Agendado, depois do aceite.
      agenda_url:    (agenda_url(appointment.signed_id(purpose: :agenda, expires_in: 60.days)) if appointment.status == "confirmed"),
      metodo_pagamento: appointment.metodo_pagamento
    }.merge(pix_payload(appointment))
  end

  private

  # Reserva os 35% no cartão salvo. Devolve:
  #   [:ok]                     valor reservado, segue o fluxo normal
  #   [:action, client_secret]  banco pediu 3DS; o navegador conclui
  #   [:declined, mensagem]     não deu; pedido cancelado antes de o dono
  #                             saber, e a vaga volta pra lista
  def authorize_prepayment!(appointment, log_tag)
    # Vale cobriu o serviço: nada a reservar no cartão.
    return [:ok] if appointment.prepayment_amount.to_f < Appointment::PREPAGO_MINIMO

    amount_cents = (appointment.prepayment_amount.to_f * 100).round
    current_user.stripe_customer!
    intent = StripeService.new.create_payment_intent(
      amount_cents:      amount_cents,
      customer_id:       current_user.stripe_customer_id,
      payment_method_id: current_user.stripe_payment_method_id,
      metadata:          { appointment_id: appointment.id, kind: "last_minute_prepayment" },
      idempotency_key:   "reserva-lm-#{appointment.id}"
    )

    case intent.status
    when "requires_capture"
      # Valor reservado: agora o pedido existe pro dono, e os 3 minutos de
      # aceite começam a contar daqui (o tempo do Stripe não sai do prazo).
      promovido = false
      appointment.with_lock do
        appointment.update_columns(stripe_payment_intent_id: intent.id, updated_at: Time.current)
        if appointment.status == "awaiting_payment" && !appointment.acceptance_expired?
          appointment.update_columns(status: "pending_acceptance",
                                     acceptance_expires_at: Time.current + Appointment::ACCEPTANCE_TTL)
          promovido = true
        end
      end
      unless promovido
        # Prazo vencido ou o cliente desistiu enquanto o banco respondia: a
        # reserva recém-feita é desfeita aqui (chave idempotente, cancelar
        # duas vezes não faz mal).
        appointment.expire!
        appointment.liberar_reserva!
        return [:declined, "A reserva demorou demais pra ser confirmada e a vaga foi liberada. Nada foi cobrado."]
      end
      [:ok]
    when "requires_action"
      appointment.update_columns(stripe_payment_intent_id: intent.id, updated_at: Time.current)
      [:action, intent.client_secret]
    else
      begin
        StripeService.new.cancel(intent.id)
      rescue => e
        Rails.logger.warn("#{log_tag} cancel do intent #{intent.id} falhou: #{e.message}")
      end
      appointment.update_columns(status: "cancelled", updated_at: Time.current)
      Rails.logger.warn("#{log_tag} intent #{intent.id} status=#{intent.status} appointment_id=#{appointment.id}")
      [:declined, "Não conseguimos reservar o valor nesse cartão. Tente outro cartão."]
    end
  rescue Stripe::CardError => e
    appointment.update_columns(status: "cancelled", updated_at: Time.current)
    Rails.logger.warn("#{log_tag} card_error appointment_id=#{appointment.id} code=#{e.code} msg=#{e.message}")
    [:declined, "O cartão recusou a reserva dos #{(Appointment::PREPAYMENT_PCT * 100).round}%. Tente outro cartão."]
  rescue Stripe::StripeError => e
    appointment.update_columns(status: "cancelled", updated_at: Time.current)
    Rails.logger.error("#{log_tag} stripe_error appointment_id=#{appointment.id} #{e.class}: #{e.message}")
    [:declined, "Não conseguimos falar com o processador do cartão agora. Tente de novo em instantes."]
  end

  # Pedido pronto pro dono: avisa e agenda a expiração do aceite. Job fora
  # da transação — se falhar, a lazy expiration ainda cobre.
  def start_acceptance!(appointment, log_tag)
    notify_owner_of_request(appointment, log_tag)
    ExpireDisponivelAcceptanceJob.set(wait: Appointment::ACCEPTANCE_TTL).perform_later(appointment.id)
  rescue => job_err
    Rails.logger.warn("#{log_tag} falha ao enfileirar ExpireDisponivelAcceptanceJob: #{job_err.message}")
  end

  # Mesmo objeto que a folha de reserva monta pra tela de espera.
  def pedido_para_espera(a)
    cw = a.car_wash
    {
      id:         a.id,
      status:     a.status_para_cliente,
      expires_at: a.acceptance_expires_at.iso8601,
      seconds:    a.seconds_until_expiry,
      slot:       a.scheduled_at.iso8601,
      seen_at:    a.acceptance_seen_at&.in_time_zone("America/Sao_Paulo")&.strftime("%H:%M"),
      prepayment: a.prepayment_amount.to_f,
      total:      a.effective_price,
      desconto:   a.reward_discount.to_f,
      pix:        a.pix?,
      car_wash: {
        id: cw.id, name: cw.name, logo_url: cw.logo_url, address: cw.address,
        logradouro: cw.logradouro, numero: cw.numero, bairro: cw.bairro, cidade: cw.cidade, uf: cw.uf,
        route_address: cw.endereco_rota, latitude: cw.latitude, longitude: cw.longitude
      },
      service: { id: a.service.id, title: a.service.title, duration: a.service.duration, price: a.effective_price }
    }
  end

  def request_payload(appointment)
    {
      ok:             true,
      appointment_id: appointment.id,
      expires_at:     appointment.acceptance_expires_at.iso8601,
      seconds:        [(appointment.acceptance_expires_at - Time.current).round, 0].max,
      prepayment:     appointment.prepayment_amount.to_f,
      total:          appointment.effective_price,
      reward_discount: appointment.reward_discount.to_f,
      payment_status: appointment.stripe_payment_intent_id.present? ? "authorized" : "pending",
      metodo_pagamento: appointment.metodo_pagamento,
      # o carro que entra no lava-rápido na espera em 3D (app)
      carro_espera: Carta.carro_espera(current_user)
    }
  end

  # O código Pix do pedido aceito: "copia e cola", a imagem do QR e o prazo.
  def pix_payload(appointment)
    return {} unless appointment.awaiting_pix?
    {
      pix: {
        codigo:     appointment.pix_codigo,
        qr_url:     appointment.pix_qr_url,
        valor:      appointment.prepayment_amount.to_f,
        expires_at: appointment.acceptance_expires_at&.iso8601,
        seconds:    appointment.seconds_until_expiry,
        # Chave de teste: a tela mostra "Simular pagamento (teste)".
        teste:      StripeService.teste?
      }
    }
  end

  def usar_vale?
    params[:use_reward].to_s != "false"
  end

  def release_prepayment(appointment)
    return if appointment.stripe_payment_intent_id.blank?
    StripeService.new.cancel(appointment.stripe_payment_intent_id)
  rescue => e
    Rails.logger.warn("[Disponivel#cancel] falha ao liberar #{appointment.stripe_payment_intent_id}: #{e.message}")
  end

  # A regra de "o que o Last Minute vende" mora em Service.last_minute — o
  # mesmo scope que a validação do agendamento consulta, pra lista e backend
  # nunca mais discordarem.
  def last_minute_services(car_wash)
    car_wash.services.last_minute.order(:price)
  end

  # Avisa o dono que caiu um pedido de Last Minute.
  #
  # Sem isto o pedido só existia pra quem já estivesse com o painel aberto: o
  # app do dono descobre solicitação por polling de 10s, e o aceite morre em
  # ACCEPTANCE_TTL (3 min). Dono com o celular no bolso — que é o normal
  # durante o expediente — nunca ficava sabendo, e o cliente recebia uma recusa
  # por tempo esgotado que ninguém decidiu. É o pedido mais urgente do produto
  # e era o único evento do app que não notificava.
  #
  # Nunca deixa a criação falhar: o pedido já está salvo e válido: push é aviso,
  # não parte da transação.
  def notify_owner_of_request(appointment, log_tag)
    owner = appointment.car_wash&.user
    if owner.blank?
      Rails.logger.warn("#{log_tag} sem dono pra notificar car_wash_id=#{appointment.car_wash_id}")
      return
    end
    # Dono e atendentes da equipe: quem estiver com o celular na mão aceita.
    atendentes = User.where(id: appointment.car_wash.attendant_invitations.accepted.select(:attendant_id))
    destinos   = ([owner] + atendentes.to_a).uniq.reject { |u| u == appointment.user } # dono testando no próprio lava-rápido
    return if destinos.empty?

    horario = appointment.scheduled_at.in_time_zone("America/Sao_Paulo").strftime("%H:%M")
    minutos = (Appointment::ACCEPTANCE_TTL / 60).to_i
    notifier = ExpoPushNotifier.new

    destinos.each do |destino|
      notifier.notify_user(
        destino,
        title: "Novo pedido Last Minute · #{horario}",
        body:  "#{appointment.display_client} quer #{appointment.service&.title}. " \
               "Você tem #{minutos} min pra aceitar.",
        data: {
          type:           "disponivel_request",
          role:           destino == owner ? "owner" : "attendant",
          appointment_id: appointment.id,
          car_wash_id:    appointment.car_wash_id,
          expires_at:     appointment.acceptance_expires_at&.iso8601
        },
        # Urgente: canal "pedidos" no Android e "time-sensitive" no iPhone,
        # que passa pelo modo foco. O dono tem 3 minutos.
        channel_id:         "pedidos",
        interruption_level: "time-sensitive"
      )
    end
  rescue => e
    Rails.logger.error("#{log_tag} push pro dono falhou: #{e.class}: #{e.message}")
  end

  # Delega para Appointment.expire_stale_disponivel_acceptances! — método
  # throttled e centralizado (Render free tier pode não rodar o job async).
  def expire_stale_acceptances!
    Appointment.expire_stale_disponivel_acceptances!
  end

  # Esta era a QUARTA cópia da mesma regra: "cabe antes de fechar e tem
  # capacidade pela duração inteira do serviço". A listagem tinha a sua, o
  # available_times tinha a sua, o /disponivel tinha a sua, e o checkout tinha
  # esta. Toda vez que duas divergiam, um caminho oferecia o que o outro
  # negava — foi assim que a Lavagem Completa nunca aparecia no Last Minute e
  # que uma lavagem de 90 min podia ser anunciada numa vaga que o checkout
  # recusava. Agora todas perguntam ao model.
  def slot_available?(car_wash, slot, service = nil)
    car_wash.last_minute_cabe?(slot, service)
  end
end
