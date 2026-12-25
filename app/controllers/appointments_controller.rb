class AppointmentsController < ApplicationController
  # Tempo pra passar pela confirmação depois de escolher o horário.
  FOLGA_CONFIRMACAO = 5.minutes

  before_action :authenticate_user!
  # O app manda o login no cabeçalho Authorization, sem o token CSRF do
  # formulário. O cancelamento fica livre só nesse caso: um site de terceiros
  # não consegue enviar esse cabeçalho, então no navegador a proteção segue.
  skip_before_action :verify_authenticity_token, if: -> {
    action_name.in?(%w[create authorized]) ||
      (action_name.in?(%w[cancel ajuda]) && request.authorization.to_s.start_with?('Bearer '))
  }
  before_action :set_appointment, only: [:show, :cancel, :help, :authorized, :ajuda]
  before_action :set_car_wash, only: [:new, :create]
  # Cleanup lazy de Disponíveis vencidos a cada acesso. Throttled no model
  # (1x/30s app-wide) — não pesa no banco mesmo com polling frequente.
  before_action -> { Appointment.expire_stale_disponivel_acceptances! }, only: [:index, :create]

  def new
    if @car_wash.nil?
      redirect_to car_washes_path, alert: "Lava-rápido não encontrado."
      return
    end
    if @car_wash.services.empty?
      redirect_to car_washes_path, alert: "O lava-rápido selecionado não tem serviços disponíveis."
      return
    end
    @appointment = Appointment.new(car_wash: @car_wash)
  end

  def index
    respond_to do |format|
      format.html do
        # "Meus agendamentos" é do cliente. Dono e atendente têm a Agenda da
        # loja; antes a página do cliente abria vazia, com o aviso "Acesso não
        # autorizado" das chamadas de cliente.
        if current_user.owner? || current_user.attendant?
          return redirect_to owner_car_wash_appointments_path
        end
        # A página do site é o porte da aba Agenda do app e lê o mesmo JSON,
        # embutido nela (sem esperar uma segunda requisição).
        @payload = appointments_payload
      end

      format.json do
        render json: appointments_payload
      end
    end
  rescue StandardError => e
    Rails.logger.error("Erro em AppointmentsController#index: #{e.message}")
    render json: { error: "Erro interno: #{e.message}" }, status: :internal_server_error
  end

  # Status em que um agendamento comum já existe pro cliente (ocupando vaga).
  ATIVOS_COMUM = %w[confirmed awaiting_payment].freeze

  def create
    # Loja da URL, ativa, e serviço DESTA loja. Antes o agendamento era
    # montado com o car_wash_id do corpo do pedido e o service_id de qualquer
    # loja, enquanto a capacidade era conferida na loja da URL.
    if @car_wash.nil?
      return responder_erro("Lava-rápido não encontrado.", :not_found)
    end
    service = @car_wash.services.find_by(id: params.dig(:appointment, :service_id))
    if params.dig(:appointment, :service_id).blank?
      return responder_erro("Selecione um serviço.", :unprocessable_entity)
    end
    return responder_erro("Serviço não encontrado neste lava-rápido.", :not_found) unless service

    @appointment = @car_wash.appointments.new(service: service, user: current_user, appointment_type: "regular")

    # Idempotência: o site manda uma chave por tentativa de confirmação. A
    # mesma chave de novo (retry, timeout, duplo clique) devolve o agendamento
    # já criado, sem criar outro nem cobrar de novo.
    chave = chave_idempotencia
    if chave && (anterior = current_user.appointments.find_by(idempotency_key: chave))
      if ATIVOS_COMUM.include?(anterior.status)
        return responder_criado(anterior, repetido: true)
      end
      # A tentativa anterior com esta chave não vingou (cartão recusado, 3DS
      # abandonado): a chave fica livre pra esta.
      anterior.update_columns(idempotency_key: nil)
    end
    @appointment.idempotency_key = chave

    # "Agendar outro carro": o cliente informa a placa do outro veículo. Sem
    # placa, vale o carro do perfil (o fluxo de sempre).
    placa_outro = User.normalizar_placa(params.dig(:appointment, :vehicle_plate))
    if placa_outro
      unless placa_outro.match?(User::FORMATO_PLACA)
        return responder_erro("Placa inválida (ex: ABC1D23 ou ABC1234).", :unprocessable_entity, code: "invalid_plate")
      end
      if placa_outro != current_user.vehicle_plate
        @appointment.vehicle_plate = placa_outro
        # Carro já cadastrado: o modelo vem do cadastro.
        @appointment.vehicle_model = params.dig(:appointment, :vehicle_model).to_s.strip.first(60).presence ||
                                     current_user.user_vehicles.find_by(plate: placa_outro)&.model
      end
    end

    scheduled_date = params[:appointment][:date]
    scheduled_time = params[:appointment][:time]

    unless scheduled_date.present? && scheduled_time.present?
      return responder_erro("Data e horário são obrigatórios.", :unprocessable_entity)
    end

    begin
      date_parts = scheduled_date.split('-').map(&:to_i)
      time_parts = scheduled_time.split(':').map(&:to_i)
      @appointment.scheduled_at = Time.zone.local(date_parts[0], date_parts[1], date_parts[2], time_parts[0], time_parts[1], 0)
      raise ArgumentError if @appointment.scheduled_at.nil?
    rescue StandardError
      return responder_erro("Data ou horário inválidos.", :unprocessable_entity)
    end

    # Horário que já começou não é agendável. A folga de 5 min de antes só
    # valia pra quem passou pela confirmação no limite; a trava de 45 min
    # abaixo já cobre esse caso, então aqui não há tolerância.
    if @appointment.scheduled_at < Time.current
      return responder_erro("Não é possível agendar para um horário no passado.", :unprocessable_entity)
    end

    # Trava de 45 min do agendamento comum (abaixo disso a vaga é do Last
    # Minute). A lista só oferece horário a 45 min ou mais; aqui há 5 min de
    # folga, o tempo de passar pela confirmação. Sem a folga, quem escolhia um
    # horário no limite sempre o perdia no último clique.
    faltam = @appointment.scheduled_at - Time.current
    if faltam >= 0 && faltam < PrecoDinamico::TRAVA_AGENDAMENTO - FOLGA_CONFIRMACAO
      return responder_erro("Esse horário ficou a menos de 45 minutos e não pode mais ser agendado. Escolha outro horário.",
                            :unprocessable_entity, code: "slot_locked")
    end

    start_time = @appointment.scheduled_at
    end_time   = start_time + service.duration.minutes

    operating_hours = @car_wash.operating_hours.where(day_of_week: start_time.wday)
    unless operating_hours.any?
      return responder_erro("O lava-rápido não está disponível no dia selecionado.", :unprocessable_entity)
    end

    within_operating_hours = operating_hours.any? do |oh|
      start_min = start_time.hour * 60 + start_time.min
      end_min   = end_time.hour * 60   + end_time.min
      opens_at  = oh.opens_at.hour * 60  + oh.opens_at.min
      closes_at = oh.closes_at.hour * 60 + oh.closes_at.min
      start_min >= opens_at && end_min <= closes_at
    end

    unless within_operating_hours
      return responder_erro("O horário selecionado está fora do horário de funcionamento.", :unprocessable_entity)
    end

    # Limite e faltas (User#restricao_agendamento). Vem antes da pausa e da
    # disponibilidade: se a pessoa não pode agendar, o motivo é este, não o
    # horário.
    erro = regra_de_agendamento(start_time)
    if erro
      status = erro[:code] == "card_required" ? :payment_required : :unprocessable_entity
      respond_to do |format|
        format.html { redirect_to car_wash_path(@car_wash, anchor: 'booking'), alert: erro[:error] }
        format.json { render json: erro, status: status }
      end
      return
    end
    com_sinal = current_user.restricao_agendamento&.dig(:tipo) == :sinal

    # Pausa do dono. Vale aqui e não só na listagem: listar e criar sempre
    # precisam concordar. A mensagem diz até quando, senão o cliente só sabe
    # que não pode e não sabe quando poderá.
    if @car_wash.pausado_para?(start_time)
      volta = @car_wash.paused_until.in_time_zone("America/Sao_Paulo").strftime("%H:%M")
      return responder_erro("O lava-rápido pausou os agendamentos até #{volta}. Escolha um horário depois disso.", :unprocessable_entity)
    end

    saved     = false
    conflict  = false
    duplicado = nil

    # A trava na linha do lava-rápido serializa toda criação nele (comum e
    # Last Minute): duas abas, dois clientes ou um retry só passam um de cada
    # vez, e cada um confere a capacidade e a duplicidade já vendo o outro.
    ActiveRecord::Base.transaction do
      @car_wash.lock!

      # Mesmo cliente, mesma loja, mesmo serviço, mesmo horário, ainda ativo
      # e MESMO CARRO: é a mesma reserva de novo (duas abas, voltar e
      # reconfirmar). Um segundo carro só entra pelo "Agendar outro carro",
      # com outra placa; o limite do dia e a capacidade continuam valendo.
      placa_nova = @appointment.vehicle_plate.presence || current_user.vehicle_plate.presence
      duplicado = Appointment.occupying_capacity
        .where(user_id: current_user.id, car_wash_id: @car_wash.id, service_id: service.id, scheduled_at: start_time)
        .detect { |a| (a.vehicle_plate.presence || current_user.vehicle_plate.presence) == placa_nova }
      raise ActiveRecord::Rollback if duplicado

      # Capacidade pelo PICO de carros simultâneos na janela do serviço, a
      # mesma regra da grade (available_times) e da validação do model.
      # Antes contava qualquer sobreposição: dois serviços que só se
      # encostavam somavam como simultâneos.
      pico = Appointment.peak_concurrency_during(car_wash: @car_wash, start_at: start_time, end_at: end_time)
      if pico >= @car_wash.capacity_for(start_time)
        conflict = true
        raise ActiveRecord::Rollback
      end

      # Vale de fidelidade: entra sozinho (o cliente desliga mandando
      # use_reward=false). Com o vale cobrindo quase tudo, não há sinal pra
      # cobrar — o Stripe não cobra abaixo de R$ 0,50.
      # Preço do horário (Hora Off / Hora Pico), recalculado aqui: o servidor
      # não confia no preço que o app mostrou.
      preco = PrecoDinamico.new(@car_wash).para(service, start_time)
      @appointment.aplicar_preco(preco)
      vale = usar_vale? ? @appointment.aplicar_vale_disponivel(preco.preco) : nil
      com_sinal &&= (@appointment.effective_price * Appointment::PREPAYMENT_PCT).round(2) >= Appointment::PREPAGO_MINIMO

      # Com sinal, o horário fica preso só enquanto o banco cobra (como o
      # Last Minute no 3DS) e não aparece pro dono até virar confirmed.
      if com_sinal
        @appointment.status = 'awaiting_payment'
        @appointment.acceptance_expires_at = Time.current + Appointment::PAYMENT_AUTH_TTL
      else
        @appointment.status = 'confirmed'
      end
      saved = @appointment.save
      raise ActiveRecord::Rollback unless saved
      vale&.reservar!(@appointment)
    end

    if duplicado
      codigo = "LV-#{duplicado.id.to_s.rjust(4, '0')}"
      return responder_erro("Você já tem este horário marcado (#{codigo}). Ele está na sua Agenda; nada foi cobrado de novo.",
                            :conflict, code: "duplicate", appointment_id: duplicado.id, outro_carro: true)
    end

    if conflict
      return responder_erro("Este horário acabou de lotar. Escolha outro.", :conflict, code: "slot_full")
    end

    unless saved
      return responder_erro(@appointment.errors.full_messages.join(', ').presence || "Erro ao criar o agendamento.", :unprocessable_entity)
    end

    if com_sinal
      resultado, detalhe = @appointment.cobrar_sinal!
      if resultado == :declined
        render json: { error: detalhe, code: "card_declined" }, status: :payment_required
        return
      end
      if resultado == :action
        begin
          ExpireDisponivelAcceptanceJob.set(wait: Appointment::PAYMENT_AUTH_TTL).perform_later(@appointment.id)
        rescue => e
          Rails.logger.warn("[Appointments#create] expiração do sinal não enfileirada: #{e.message}")
        end
        render json: {
          ok: true, requires_action: true, appointment_id: @appointment.id, client_secret: detalhe,
          publishable_key: ENV["STRIPE_PUBLISHABLE_KEY"].presence || Rails.application.credentials.dig(:stripe, :publishable_key),
          deposit: @appointment.prepayment_amount.to_f
        }
        return
      end
    end

    enviar_confirmacao(@appointment)
    responder_criado(@appointment)
  end

  # POST /appointments/:id/authorized — o banco confirmou o sinal (3DS). O
  # servidor confere com o Stripe; o que o aparelho diz não é confiado.
  def authorized
    a = @appointment
    return render(json: { ok: true, appointment_id: a.id, deposit: a.prepayment_amount.to_f, agenda_url: agenda_link(a) }) if a.status == "confirmed"
    unless a.status == "awaiting_payment" && a.stripe_payment_intent_id.present?
      return render json: { error: "O tempo para confirmar no banco acabou e o horário foi liberado.", code: "expired" },
                    status: :unprocessable_entity
    end

    # O banco confirmou depois do prazo: o horário já não estava guardado pra
    # este cliente (outro pode ter ficado com ele). Libera a reserva no cartão
    # em vez de confirmar por cima e lotar o horário.
    if a.acceptance_expired?
      a.recusar_sinal!(a.stripe_payment_intent_id)
      return render json: { error: "O tempo para confirmar no banco acabou e o horário foi liberado. Nada foi cobrado.", code: "expired" },
                    status: :unprocessable_entity
    end

    intent = StripeService.new.retrieve(a.stripe_payment_intent_id)
    unless intent.status == "requires_capture"
      _, msg = a.recusar_sinal!(a.stripe_payment_intent_id, "O banco não confirmou o sinal. Nada foi cobrado; tente de novo ou use outro cartão.")
      return render json: { error: msg, code: "card_declined" }, status: :payment_required
    end

    a.with_lock { a.confirmar_sinal! if a.status == "awaiting_payment" && !a.acceptance_expired? }
    a.reload
    unless a.status == "confirmed"
      return render json: { error: "O tempo para confirmar no banco acabou e o horário foi liberado. Nada foi cobrado.", code: "expired" },
                    status: :unprocessable_entity
    end
    enviar_confirmacao(a)
    render json: { ok: true, appointment_id: a.id, deposit: a.prepayment_amount.to_f, agenda_url: agenda_link(a) }
  rescue Stripe::StripeError => e
    Rails.logger.error("[Appointments#authorized] #{e.class}: #{e.message}")
    render json: { error: "Não conseguimos confirmar com o banco agora. Tente de novo em instantes." }, status: :bad_gateway
  end

  # Mesmo JSON da aba Agenda do app; a página HTML também o usa (embutido).
  private def appointments_payload
    # Pedido de devolução com o prazo do dono vencido resolve aqui (sem fila).
    NaoAtendido.vencer!(NaoAtendido.where(user_id: current_user.id))
    # awaiting_payment é a reserva ainda na janela do banco (3DS): não é
    # agendamento até o banco confirmar.
    #
    # O site (todos=1, e a página HTML) também recebe o Pix aceito esperando
    # pagamento: ele aparece em Próximos com o prazo. O app segue recebendo o
    # conjunto de antes até ser atualizado pra mostrar esse status.
    fora = request.format.html? || params[:todos].present? ? %w[awaiting_payment] : %w[awaiting_payment awaiting_pix]
    all = current_user.appointments
      .where.not(status: fora)
      .includes(:service, :review, :vale_aplicado, :nao_atendido, car_wash: :loyalty_program)
      .order(scheduled_at: :desc)
      .reject(&:tentativa_sem_efeito?)

    # Último 4 dígitos do próprio telefone do cliente — usado no card do
    # app pro cliente ver qual código dizer ao lava-rápido quando chegar.
    phone_digits = current_user.phone.to_s.gsub(/\D/, "")
    phone_last4  = phone_digits.length >= 4 ? phone_digits.last(4) : nil

    all.map { |a|
      # show_code: de 15 min antes do horário agendado até 5 min depois
      # (buffer pequeno pra quando o cliente chega atrasado). Só em
      # confirmed — depois de attended/no_show/cancelled não faz sentido.
      show_code = a.status == "confirmed" &&
                  a.scheduled_at <= Time.current + 15.minutes &&
                  a.scheduled_at >= Time.current - 5.minutes

      review_data = a.review ? {
        id:      a.review.id,
        rating:  a.review.rating,
        tags:    a.review.tags_list,
        comment: a.review.comment
      } : nil

      situacao = a.situacao_para_cliente
      {
        id:               a.id,
        status:            a.status,
        # Status como o cliente entende (tempo esgotado ≠ cancelado) e o que
        # aconteceu com o dinheiro (sinal, reserva, estorno, Pix).
        status_cliente:    a.status_para_cliente,
        status_rotulo:     situacao[:rotulo],
        pagamento_texto:   situacao[:texto],
        metodo_pagamento:  a.metodo_pagamento,
        # Last Minute aceito: até quando o cliente ainda pode desistir com
        # estorno integral (2 min depois do aceite).
        cancelavel_ate:    a.arrependimento_ate&.iso8601,
        outro_carro:       a.vehicle_plate.presence && [a.vehicle_model.presence, a.vehicle_plate].compact.join(" · "),
        prepayment:        a.prepayment_amount.to_f,
        expires_at:        (a.acceptance_expires_at&.iso8601 if %w[pending_acceptance awaiting_pix].include?(a.status)),
        cancelled_by_loja: %w[owner attendant agent closure admin].include?(a.cancelled_by_role.to_s),
        appointment_type:  a.appointment_type,
        scheduled_at:      a.scheduled_at,
        reviewed:          a.review.present?,
        review_id:         a.review&.id,
        review:            review_data,
        phone_last4:       phone_last4,
        show_code:         show_code,
        # Sinal pago no app (agendamento comum de quem tem faltas recentes):
        # volta pro cartão se cancelar dentro do prazo.
        deposit:           (a.regular? && a.stripe_payment_intent_id.present?) ? a.prepayment_amount.to_f : nil,
        # Botão Ajuda (do início até 24h depois) e o pedido de devolução do
        # Last Minute pago, quando houver.
        ajuda:             a.ajuda_disponivel?,
        ajuda_ate:         a.scheduled_at && (a.scheduled_at + NaoAtendido::JANELA_AJUDA).iso8601,
        reembolso_possivel: a.reembolso_possivel? && a.nao_atendido.nil?,
        reembolso_valor:   a.reembolso_possivel? ? a.prepayment_amount.to_f : nil,
        reembolso:         a.nao_atendido&.resumo_cliente,
        car_wash: {
          id:   a.car_wash.id,
          name: a.car_wash.name,
          logo_url: a.car_wash.logo_url,
          # Coordenada e endereço pro botão "Ver rota" do card abrir o app de
          # mapas direto. Sem isso o app só conseguia levar pra tela do
          # lava-rápido, que não é rota.
          latitude:  a.car_wash.latitude,
          longitude: a.car_wash.longitude,
          address:   a.car_wash.address,
          route_address: a.car_wash.endereco_rota
        },
        service: {
          id:       a.service.id,
          title:    a.service.title,
          price:    a.effective_price,
          duration: a.service.duration
        },
        reward: vale_do(a)
      }
    }
  end

  def show
  end

  def cancel
    current_time = Time.current.in_time_zone("America/Sao_Paulo")

    # Só confirmados podem ser cancelados. Impede cancelar attended/no_show/
    # rejected/cancelled (edge cases em que status != 'cancelled' deixava passar).
    unless @appointment.status == 'confirmed'
      message = "Apenas agendamentos confirmados podem ser cancelados."
      respond_to do |format|
        format.html { redirect_to appointments_path, alert: message }
        format.json { render json: { error: message }, status: :unprocessable_entity }
      end
      return
    end

    if @appointment.disponivel?
      message = "Last Minute aceito se cancela pela tela do pedido, só nos 2 minutos depois do aceite."
      respond_to do |format|
        format.html { redirect_to appointments_path, alert: message }
        format.json { render json: { error: message }, status: :unprocessable_entity }
      end
      return
    end

    minutes_until = ((@appointment.scheduled_at - current_time) / 60).to_i
    if minutes_until <= 120
      deadline = @appointment.scheduled_at.in_time_zone("America/Sao_Paulo") - 2.hours
      message = "Prazo de cancelamento encerrou em #{deadline.strftime('%H:%M')} de #{deadline.strftime('%d/%m')}."
      respond_to do |format|
        format.html { redirect_to appointments_path, alert: message }
        format.json { render json: { error: message }, status: :unprocessable_entity }
      end
      return
    end

    # Transição condicional: só cancela se ainda estiver confirmado no momento
    # da trava (o dono pode ter marcado compareceu no mesmo segundo).
    cancelou = false
    @appointment.with_lock do
      if @appointment.status == 'confirmed'
        @appointment.update_columns(status: 'cancelled', updated_at: Time.current,
                                    cancelled_by_role: 'client', cancelled_by_id: current_user.id)
        cancelou = true
      end
    end
    unless cancelou
      message = "Este agendamento mudou de situação e não pode mais ser cancelado."
      respond_to do |format|
        format.html { redirect_to appointments_path, alert: message }
        format.json { render json: { error: message }, status: :unprocessable_entity }
      end
      return
    end

    # Cancelou dentro do prazo: o sinal (quem tinha) volta pro cartão.
    estorno = @appointment.estornar_prepagamento!
    @appointment.avisar_dono_cancelamento_do_cliente(estorno)
    message = mensagem_de_cancelamento(@appointment, estorno)
    respond_to do |format|
      format.html { redirect_to appointments_path, notice: message }
      format.json { render json: { ok: true, status: 'cancelled', refund: estorno, message: message,
                                   deposit: estorno == :none ? nil : @appointment.prepayment_amount.to_f } }
    end
  end

  # POST /appointments/:id/ajuda  { tipo: nao_atendido | problema | outro, relato }
  # Botão Ajuda do card (do horário do início até 24h depois). Last Minute
  # pago + "Não fui atendido" vira pedido de devolução, que o dono responde
  # (NaoAtendido); o resto vira conversa no suporte, já com o agendamento.
  def ajuda
    a = @appointment
    tipo   = params[:tipo].to_s
    relato = params[:relato].to_s.strip
    erro = if !a.ajuda_disponivel?
      "A ajuda deste agendamento fica disponível do horário do início até 24 horas depois."
    elsif !%w[nao_atendido problema outro].include?(tipo)
      "Escolha o que aconteceu."
    elsif relato.length < 5
      "Conte em poucas palavras o que aconteceu."
    elsif tipo == "nao_atendido" && a.reembolso_possivel? && a.nao_atendido
      "Você já pediu a devolução desta reserva."
    end
    return render(json: { error: erro }, status: :unprocessable_entity) if erro

    if tipo == "nao_atendido" && a.reembolso_possivel?
      caso = NaoAtendido.abrir!(a, relato)
      render json: { ok: true, reembolso: caso.resumo_cliente }
    else
      ticket = abrir_chamado_de_ajuda(a, tipo, relato)
      render json: { ok: true, ticket_id: ticket.id }
    end
  end

  def help
    flash[:notice] = "Entre em contato com o suporte para assistência com o agendamento ##{@appointment.id}."
    redirect_to appointments_path
  end

  private

  # Erro da criação no formato de cada canal (HTML redireciona, JSON traz o
  # code que o site e o app usam pra escolher a tela).
  def responder_erro(msg, status, **extra)
    respond_to do |format|
      format.html { redirect_to(@car_wash ? car_wash_path(@car_wash, anchor: 'booking') : car_washes_path, alert: msg) }
      format.json { render json: { error: msg }.merge(extra), status: status }
    end
  end

  def responder_criado(a, repetido: false)
    respond_to do |format|
      format.html { redirect_to appointments_path, notice: "Agendamento criado com sucesso!" }
      format.json { render json: { message: "Agendamento confirmado!", appointment_id: a.id,
                                   deposit: a.stripe_payment_intent_id.present? ? a.prepayment_amount.to_f : nil,
                                   total: a.effective_price,
                                   reward: vale_do(a),
                                   repeated: repetido,
                                   agenda_url: agenda_link(a) },
                           status: :created }
    end
  end

  # O que o cliente lê depois de cancelar: o horário e o destino do sinal.
  def mensagem_de_cancelamento(a, estorno)
    base = "Agendamento cancelado. O horário foi liberado."
    valor = format("R$ %.2f", a.prepayment_amount.to_f).tr(".", ",")
    case estorno
    when :ok
      "#{base} O sinal de #{valor} foi estornado pro seu cartão; o prazo pra aparecer na fatura depende do banco (em geral até 10 dias úteis)."
    when :failed
      "#{base} O estorno automático do sinal de #{valor} não foi concluído: a equipe Loov abriu um chamado e faz o estorno manualmente. Acompanhe pelo Suporte."
    else
      "#{base} Nada foi cobrado."
    end
  end

  # Chave de idempotência mandada pelo cliente (site), limitada e limpa.
  def chave_idempotencia
    k = params[:idempotency_key].to_s.strip
    k.present? ? k.first(80) : nil
  end

  # Link do .ics pro "Adicionar à agenda" da confirmação (AgendaController).
  # Vale até 60 dias, mais que a antecedência máxima de um agendamento.
  def agenda_link(a)
    agenda_url(a.signed_id(purpose: :agenda, expires_in: 60.days))
  end

  def usar_vale?
    params[:use_reward].to_s != "false"
  end

  # O vale aplicado num atendimento, como o cliente vê no resumo e na Agenda.
  def vale_do(appointment)
    v = appointment.vale_aplicado
    return nil unless v
    { description: v.description, short: v.resumo_curto, type: v.reward_type, discount: appointment.reward_discount.to_f }
  end

  def enviar_confirmacao(appointment)
    AppointmentMailer.confirmation(appointment).deliver_now
  rescue => e
    Rails.logger.error("[Appointments] Email falhou: #{e.message}")
  end

  # nil quando pode agendar; senão o JSON de erro com um code que o app e o
  # site usam pra mostrar a tela certa.
  def regra_de_agendamento(start_time)
    r = current_user.restricao_agendamento
    if r&.dig(:tipo) == :bloqueio
      return { code: "no_show_block", until: r[:ate].iso8601,
               error: "Por causa de #{r[:faltas]} faltas recentes, o agendamento comum está bloqueado até " \
                      "#{r[:ate].in_time_zone('America/Sao_Paulo').strftime('%d/%m')}. O Last Minute continua liberado." }
    end

    ativos = current_user.agendamentos_comuns_ativos
    if ativos.count >= User::LIMITE_AGENDAMENTOS
      return { code: "limit_reached",
               error: "Você já tem #{User::LIMITE_AGENDAMENTOS} agendamentos marcados. Pra marcar outro, cancele um " \
                      "ou espere um deles acontecer." }
    end

    dia = start_time.in_time_zone("America/Sao_Paulo").to_date
    mesmo_dia = current_user.appointments
      .where(car_wash_id: @car_wash.id, status: %w[confirmed awaiting_payment awaiting_pix pending_acceptance])
      .where(scheduled_at: dia.in_time_zone("America/Sao_Paulo").all_day)
    if mesmo_dia.count >= User::LIMITE_MESMO_DIA
      return { code: "same_day",
               error: "Você já tem #{User::LIMITE_MESMO_DIA} horários neste lava-rápido nesse dia." }
    end

    if r&.dig(:tipo) == :sinal && !current_user.has_payment_method?
      return { code: "card_required",
               error: "Por causa de faltas recentes, o agendamento comum pede um sinal de " \
                      "#{(Appointment::PREPAYMENT_PCT * 100).round}% no cartão até " \
                      "#{r[:ate].in_time_zone('America/Sao_Paulo').strftime('%d/%m')}. Cadastre um cartão pra continuar." }
    end
    nil
  end

  def end_time(a)
    a.scheduled_at + a.service.duration.minutes
  end

  def active_status?(a)
    %w[pending confirmed pending_acceptance].include?(a.status)
  end

  def abrir_chamado_de_ajuda(a, tipo, relato)
    titulo = { "nao_atendido" => "Não fui atendido", "problema" => "Fui atendido, mas tive um problema", "outro" => "Ajuda com o agendamento" }[tipo]
    codigo = "LV-#{a.id.to_s.rjust(4, '0')}"
    horario = a.scheduled_at.in_time_zone("America/Sao_Paulo").strftime("%d/%m às %H:%M")
    ticket = current_user.support_tickets.create!(
      category: tipo == "outro" ? "outro" : (a.disponivel? ? "disponivel" : "agendamento"),
      status: "open", car_wash: a.car_wash,
      description: "#{titulo} · #{codigo}"
    )
    ticket.messages.create!(
      user: current_user, from_admin: false,
      body: "#{relato}\n\n#{titulo} · #{codigo} · #{a.car_wash.name} · #{a.service&.title} · #{horario}"
    )
    ticket
  end

  def set_appointment
    @appointment = Appointment.find(params[:id])
    unless @appointment.user_id == current_user.id
      redirect_to root_path, alert: 'Acesso não autorizado.'
    end
  end

  # Só lava-rápido no ar (ativo e configurado) recebe agendamento: o resto
  # some das listas e não pode ser reservado por um link antigo.
  def set_car_wash
    car_wash_id = params[:car_wash_id] || params[:appointment]&.dig(:car_wash_id)
    @car_wash   = CarWash.no_ar.find_by(id: car_wash_id) if car_wash_id.present?
  end

  def appointment_params
    params.require(:appointment).permit(:car_wash_id, :service_id)
  end
end
