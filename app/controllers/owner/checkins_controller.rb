module Owner
  class CheckinsController < ApplicationController
    skip_before_action :verify_authenticity_token
    before_action :authenticate_user!
    before_action :ensure_owner_or_attendant
    before_action :load_appointment, only: [:attend, :no_show, :revert, :update_service, :cancel, :apply_reward]

    # GET /owner/checkins/today
    def today
      car_wash = current_car_wash
      return render json: { error: "Lava-rápido não encontrado." }, status: :not_found unless car_wash

      today_start = Time.current.beginning_of_day
      today_end   = Time.current.end_of_day

      # ── Programa de fidelidade ─────────────────────────────────────────
      loyalty = car_wash.loyalty_program&.active? ? car_wash.loyalty_program : nil

      # Pré-carrega contagem de visitas por usuário (evita N+1)
      # Filtra pela data de criação do programa para respeitar o ciclo correto
      loyalty_counts = {}
      if loyalty
        user_ids = car_wash.appointments
          .where(scheduled_at: today_start..today_end)
          .where.not(status: "cancelled")
          .where.not(user_id: nil)
          .pluck(:user_id).uniq

        if user_ids.any?
          counts = Appointment
            .where(car_wash_id: car_wash.id, user_id: user_ids, status: "attended")
            .where("scheduled_at >= ?", loyalty.created_at)
            .que_contam_carimbo
            .group(:user_id)
            .count
          loyalty_counts = counts
        end
      end

      appointments = car_wash.appointments
        .where(scheduled_at: today_start..today_end)
        .where.not(status: %w[cancelled awaiting_payment awaiting_pix])
        .includes(:service, :user, :vale_aplicado, :vehicle_check, :car_wash)
        .order(:scheduled_at)
        .map { |a| serialize_appointment(a, loyalty, loyalty_counts) }

      # walk_in: false — avulsos nascem 'attended' e mesmo via Reverter
      # não fazem sentido como pendência (são lançamentos diretos do dono).
      unresolved_past = car_wash.appointments
        .where(status: "confirmed", walk_in: false)
        .where("scheduled_at < ?", today_start)
        .includes(:service, :user, :vehicle_check, :car_wash)
        .order(:scheduled_at)
        .map { |a| serialize_appointment(a, loyalty, loyalty_counts) }

      # Atendido é o que terminou. Avulso em andamento nasce "attended", mas
      # conta em "Em aberto" (pending) junto com quem ainda vai ser atendido,
      # e só entra no faturado quando acaba — o mesmo que o card mostra.
      concluidos     = appointments.select { |a| a[:status] == "attended" && !a[:em_andamento] }
      total_attended = concluidos.size
      total_no_show  = appointments.count { |a| a[:status] == "no_show" }
      total_pending  = appointments.count { |a| a[:status] == "confirmed" || a[:em_andamento] }

      # Receita do dono: preço cheio - comissão Loov (5% só nos disponíveis).
      # Usa Appointment::COMMISSION_PCT pra blindar contra mudança futura
      # da regra de comissão.
      revenue_today = concluidos.sum do |a|
        commission = a[:is_disponivel] ? (a[:price].to_f * Appointment::COMMISSION_PCT) : 0
        (a[:price].to_f - commission).round(2)
      end
      # Falta paga: o que o cliente pagou no app fica com o lava-rápido (menos
      # a taxa da Loov no Last Minute) e entra no faturado do dia do horário.
      faltas_hoje   = car_wash.appointments.faltas_pagas.where(scheduled_at: today_start..today_end)
      faltas_receita = faltas_hoje.sum(Appointment::FALTA_NET_SQL).to_f
      revenue_today += faltas_receita

      avg_7_days = (1..7).map do |i|
        d_start = i.days.ago.beginning_of_day
        d_end   = i.days.ago.end_of_day
        car_wash.appointments
          .faturados
          .where(scheduled_at: d_start..d_end)
          .joins(:service)
          .sum(Appointment::NET_REVENUE_SQL).to_f
      end.sum / 7.0

      services = car_wash.services.order(:title).map do |s|
        { id: s.id, title: s.title, price: s.price.to_f }
      end

      render json: {
        appointments:    appointments,
        unresolved_past: unresolved_past,
        services:        services,
        # Últimas mudanças (só o dono: fala de dinheiro). O painel do
        # computador mostra na coluna da direita.
        mudancas:        current_user.owner? ? UltimasMudancas.para(car_wash) : [],
        # Ficha do carro: o card do app oferece a ficha de entrada quando ligada.
        vehicle_check: {
          enabled:          car_wash.vehicle_check_enabled,
          mode:             car_wash.vehicle_check_mode,
          skippable:        car_wash.vehicle_check_skippable,
          photos_available: FichaStorage.configurado?
        },
        loyalty: loyalty ? {
          active:           true,
          visits_required:  loyalty.visits_required,
          reward_description: loyalty.reward_description
        } : { active: false },
        summary: {
          total:         appointments.count,
          attended:      total_attended,
          no_show:       total_no_show,
          pending:       total_pending,
          revenue_today: revenue_today.round(2),
          # Quanto do faturado veio de faltas pagas (o app/painel podem explicar).
          no_show_paid:  { count: faltas_hoje.count, revenue: faltas_receita.round(2) },
          avg_7_days:    avg_7_days.round(2)
        }
      }
    end

    # PATCH /owner/checkins/:id/attend
    def attend
      # Só o que estava marcado vira atendido (ou a falta marcada por engano).
      # Cancelado, recusado, Pix não pago ou pedido pendente não viram.
      unless %w[confirmed no_show].include?(@appointment.status)
        return render json: { error: "Este agendamento não está confirmado (#{@appointment.status}) e não pode ser marcado como atendido." },
                      status: :unprocessable_entity
      end
      if @appointment.ficha_pendente?
        return render json: {
          error: "Este lava-rápido exige a ficha de entrada. Faça a ficha antes de finalizar.",
          code:  "ficha_required"
        }, status: :unprocessable_entity
      end

      era_falta = @appointment.status == "no_show"
      ActiveRecord::Base.transaction do
        # attended_at marca o fim REAL do serviço — usado pelo cálculo de
        # capacidade pra liberar o slot mesmo quando o serviço terminou
        # antes da duração planejada (ex: lavagem rápida).
        @appointment.update!(status: "attended", attended_at: Time.current)

        # O pagamento do app já foi capturado no aceite (cartão) ou pago
        # (Pix). Se por algum motivo a reserva ainda estiver só autorizada,
        # captura aqui; se a captura falhar, o atendimento NÃO é finalizado
        # (antes o erro era engolido e o carro saía como pago sem cobrança).
        if @appointment.disponivel? && @appointment.stripe_payment_intent_id.present?
          stripe_service = StripeService.new
          intent = stripe_service.retrieve(@appointment.stripe_payment_intent_id)
          stripe_service.capture(@appointment.stripe_payment_intent_id) if intent.status == "requires_capture"
        end
      end

      avisar_falta_retirada(@appointment) if era_falta
      render json: { ok: true }.merge(serialize_appointment(@appointment))
    rescue Stripe::StripeError => e
      Rails.logger.error("Checkins#attend Stripe capture error: #{e.message}")
      render json: { error: "Não conseguimos confirmar o pagamento do app com o Stripe agora. Tente finalizar de novo em instantes." },
             status: :bad_gateway
    rescue => e
      render json: { error: e.message }, status: :unprocessable_entity
    end

    # PATCH /owner/checkins/:id/no_show
    def no_show
      unless %w[confirmed attended].include?(@appointment.status)
        return render json: { error: "Só um agendamento confirmado pode ser marcado como falta." }, status: :unprocessable_entity
      end
      # Regra de 18/12: falta só a partir de 15 min depois do horário marcado.
      # Antes disso o cliente ainda está dentro da tolerância de atraso.
      libera = @appointment.falta_liberada_em
      if Time.current < libera
        hora = libera.in_time_zone("America/Sao_Paulo").strftime("%H:%M")
        return render json: { error: "Falta só pode ser marcada a partir das #{hora}, 15 minutos depois do horário.", code: "cedo_pra_falta",
                              falta_liberada_em: libera.iso8601 }, status: :unprocessable_entity
      end
      # O sinal (comum) ou os 35% (Last Minute) já foram pagos e ficam com o
      # lava-rápido: falta não estorna nada.
      @appointment.update!(status: "no_show")
      avisar_falta(@appointment)
      render json: { ok: true }.merge(serialize_appointment(@appointment))
    rescue => e
      render json: { error: e.message }, status: :unprocessable_entity
    end

    # PATCH /owner/checkins/:id/revert
    def revert
      # Desfazer é só de "compareceu" ou "falta" (engano do lavador). Cancelado
      # ou recusado não volta: a vaga pode já ter sido vendida a outro.
      unless %w[attended no_show].include?(@appointment.status)
        return render json: { error: "Só dá pra desfazer \"compareceu\" ou \"falta\"." }, status: :unprocessable_entity
      end
      # Regra de 18/12: desfazer pede motivo. O app antigo (JWT) ainda não
      # manda; registra assim mesmo, marcado, até a versão nova sair.
      motivo = params[:motivo].to_s.strip
      if motivo.length < 3
        if request.headers["Authorization"].present?
          motivo = "(sem motivo: app)"
        else
          return render json: { error: "Conte em poucas palavras por que está desfazendo.", code: "motivo_obrigatorio" },
                        status: :unprocessable_entity
        end
      end
      era = @appointment.status
      unless @appointment.reverter_status!(motivo: motivo.first(200), por: current_user)
        return render json: { error: "Não dá pra desfazer: o horário já está lotado com outros carros. Cancele ou remarque um deles antes.",
                              code: "sem_capacidade" }, status: :unprocessable_entity
      end
      avisar_falta_retirada(@appointment) if era == "no_show"
      render json: { ok: true }.merge(serialize_appointment(@appointment))
    rescue => e
      render json: { error: e.message }, status: :unprocessable_entity
    end

    # PATCH /owner/checkins/:id/update_service
    def update_service
      car_wash = current_car_wash
      service  = car_wash.services.find_by(id: params[:service_id])
      return render json: { error: "Serviço não encontrado." }, status: :not_found unless service

      price = params[:price_override].present? ? params[:price_override].to_f : nil
      vale  = @appointment.vale_aplicado
      # "Encaixar mesmo assim": o dono vê o pátio e decide passar da
      # capacidade, como no registro do avulso. Horário de fechar não se fura.
      @appointment.skip_capacity_check = true if ActiveModel::Type::Boolean.new.cast(params[:force])
      # Sem preço digitado, o serviço novo sai pela mesma regra que valeu na
      # reserva: o mesmo horário, com o relógio do momento em que o cliente
      # reservou (Hora Off / Hora Pico, ou o ajuste do Last Minute de antes).
      # Agendamento sem cliente (avulso) não passa pela regra: é tabela.
      if price.nil? && !@appointment.walk_in?
        preco = PrecoDinamico.new(car_wash, agora: @appointment.created_at)
                             .para(service, @appointment.scheduled_at, last_minute: @appointment.disponivel?)
        @appointment.service = service
        @appointment.aplicar_preco(preco)
        if vale
          # Trocou de serviço com vale aplicado: o desconto é refeito sobre o
          # serviço novo (vale de serviço grátis em outro serviço abate até o
          # preço do serviço do vale; o cliente paga a diferença).
          desconto = vale.desconto_para(service, preco.preco)
          @appointment.price_override  = (preco.preco - desconto).round(2) if desconto.positive?
          @appointment.reward_discount = desconto.positive? ? desconto : nil
        else
          @appointment.reward_discount = nil
        end
        @appointment.save!
      else
        # Preço digitado pelo dono vale como está (o vale segue marcado).
        @appointment.update!(service: service, price_override: price, reward_discount: price.nil? ? nil : @appointment.reward_discount)
      end
      render json: { ok: true }.merge(serialize_appointment(@appointment))
    rescue ActiveRecord::RecordInvalid => e
      # A agenda ocupa a duração do serviço novo: trocar 5 por 60 min pode não
      # caber. Antes o dono via "A validação falhou: Scheduled at horário sem
      # capacidade (4/3 simultâneos...)"; agora a frase diz o que não cabe.
      erros   = e.record.errors[:scheduled_at].join(" ")
      minutos = service.duration.to_i
      if erros.include?("funcionamento")
        fecha = car_wash.operating_hours.find_by(day_of_week: @appointment.scheduled_at.wday)&.closes_at
        motivo = fecha ? "termina depois do horário de fechar (#{fecha.strftime('%H:%M')})" : "fica fora do horário de funcionamento"
        render json: { error: "Não cabe: com #{minutos} min, o serviço #{motivo}." }, status: :unprocessable_entity
      elsif erros.include?("capacidade")
        cap = car_wash.capacity_for(@appointment.scheduled_at)
        render json: {
          error:   "Capacidade excedida",
          code:    "capacity",
          message: "Com #{minutos} min, esse horário passa da capacidade do lava-rápido (#{cap} #{cap == 1 ? 'carro' : 'carros'} ao mesmo tempo). Encaixar mesmo assim?"
        }, status: :conflict
      else
        render json: { error: e.record.errors.full_messages.to_sentence }, status: :unprocessable_entity
      end
    rescue => e
      render json: { error: e.message }, status: :unprocessable_entity
    end

    # PATCH /owner/checkins/:id/apply_reward
    # O cliente tem um vale livre neste lava-rápido e o atendimento ainda não
    # usa: o dono aplica no balcão (quem agendou antes de ganhar, ou guardou
    # o vale e mudou de ideia). O desconto sai do preço atual do atendimento.
    def apply_reward
      unless @appointment.user && @appointment.status == "confirmed"
        return render json: { error: "Este atendimento não pode receber o vale." }, status: :unprocessable_entity
      end
      # Já pago em parte no app (Last Minute, sinal): o desconto poderia
      # passar do que falta pagar. O vale fica pra próxima visita.
      if @appointment.stripe_payment_intent_id.present?
        return render json: { error: "Reserva já paga em parte no app: o vale fica pra próxima visita." }, status: :unprocessable_entity
      end
      return render json: { error: "Este atendimento já tem um vale." }, status: :unprocessable_entity if @appointment.vale_aplicado

      ActiveRecord::Base.transaction do
        vale = @appointment.aplicar_vale_disponivel(@appointment.effective_price)
        raise ActiveRecord::RecordNotFound unless vale
        @appointment.save!(validate: false)
        vale.reservar!(@appointment)
      end
      @appointment.reload
      render json: { ok: true }.merge(serialize_appointment(@appointment))
    rescue ActiveRecord::RecordNotFound
      render json: { error: "O cliente não tem vale disponível aqui." }, status: :unprocessable_entity
    end

    # POST /owner/checkins/walk_in
    # Parâmetros:
    #   service_id, scheduled_at (HH:MM), walk_in_name, price_override
    #   force (bool) — se true, ignora a validação de capacidade. O front passa
    #     isso depois que o dono confirma "sim, quero encaixar mesmo estando
    #     cheio". Sem force, retornamos 409 com os números para o app exibir o
    #     aviso e pedir confirmação.
    def walk_in
      car_wash = current_car_wash
      return render json: { error: "Lava-rápido não encontrado." }, status: :not_found unless car_wash

      service = car_wash.services.find_by(id: params[:service_id])
      return render json: { error: "Serviço não encontrado." }, status: :not_found unless service

      time_str     = params[:scheduled_at].presence || Time.current.strftime("%H:%M")
      hour, minute = time_str.split(":").map(&:to_i)
      scheduled_at = Time.current.beginning_of_day + hour.hours + minute.minutes
      price        = params[:price_override].present? ? params[:price_override].to_f : nil
      force        = ActiveModel::Type::Boolean.new.cast(params[:force])

      # Pré-checagem de capacidade: usa pico de concorrência (sweep) — soma
      # direta de overlap conta atendimentos sequenciais que rodam back-to-back
      # como simultâneos, gerando falso "cheio".
      unless force
        cap          = car_wash.capacity_for(scheduled_at)
        duration_min = service.duration.to_i
        if duration_min > 0
          end_at = scheduled_at + duration_min.minutes
          peak = Appointment.peak_concurrency_during(
            car_wash: car_wash,
            start_at: scheduled_at,
            end_at:   end_at
          )
          if peak + 1 > cap
            render json: {
              error:    "Capacidade excedida",
              warning:  "Capacidade excedida",
              overlap:  peak,
              capacity: cap,
              message:  "Neste horário a capacidade ficaria em #{peak + 1}/#{cap} simultâneos durante a janela. Encaixar mesmo assim?"
            }, status: :conflict
            return
          end
        end
      end

      appointment = car_wash.appointments.build(
        user:           nil,
        service:        service,
        scheduled_at:   scheduled_at,
        status:         "attended",
        walk_in:        true,
        walk_in_name:   params[:walk_in_name].presence || "Avulso",
        price_override: price
      )
      # Walk-in sempre pula a validação de capacidade do model — a decisão
      # foi feita pelo dono/atendente presencialmente (com ou sem override).
      appointment.skip_capacity_check = true

      if appointment.save
        render json: { ok: true }.merge(serialize_appointment(appointment))
      else
        render json: { error: appointment.errors.full_messages.join(", ") }, status: :unprocessable_entity
      end
    end

    # PATCH /owner/checkins/:id/cancel
    def cancel
      reason = params[:reason].to_s.strip.presence

      # Walk-ins nascem com status "attended" (a cobrança/lavagem foi
      # registrada na hora). Permitimos cancelar walk-in caso o dono
      # tenha registrado errado. Para appointments regulares "attended"
      # significa serviço concluído e cobrado — bloqueio mantido.
      if @appointment.status == "attended" && !@appointment.walk_in?
        render json: { error: "Não é possível cancelar um agendamento já finalizado." }, status: :unprocessable_entity
        return
      end

      if @appointment.status == "cancelled"
        render json: { error: "Este agendamento já está cancelado." }, status: :unprocessable_entity
        return
      end

      @appointment.update_columns(
        status:               "cancelled",
        cancelled_by_id:      current_user.id,
        cancelled_by_role:    current_user.role,
        cancellation_reason:  reason,
        updated_at:           Time.current
      )

      # Last Minute cancelado pelo lava-rápido: o cliente pagou pra garantir a
      # vaga e o lava-rápido não cumpriu, então o valor volta pro cartão.
      estorno = @appointment.estornar_prepagamento!

      # Notificação in-app automática (updated_at atualizado acima)
      # Email + push apenas se o agendamento tiver usuário cadastrado
      if @appointment.user.present?
        begin
          AppointmentMailer.owner_cancellation(@appointment).deliver_now
        rescue => e
          Rails.logger.error("[CheckinsController#cancel] Email error: #{e.message}")
        end

        begin
          shop     = @appointment.car_wash&.name || "o lava-rápido"
          svc      = @appointment.service&.title || "seu atendimento"
          when_str = @appointment.scheduled_at.in_time_zone("America/Sao_Paulo").strftime("%d/%m às %H:%M")

          body  = "#{svc} em #{when_str}."
          body << " #{reason}." if reason.present?
          body << " O valor pago no app será estornado no seu cartão." if estorno == :ok
          body << " Abra o app para escolher um novo horário."

          ExpoPushNotifier.new.notify_user(
            @appointment.user,
            title: "#{shop} cancelou sua reserva",
            body:  body,
            data:  {
              type:           "appointment_cancelled",
              appointment_id: @appointment.id,
            }
          )
        rescue => e
          Rails.logger.error("[CheckinsController#cancel] Push error: #{e.message}")
        end
      end

      render json: { ok: true, refund: estorno }
    rescue => e
      render json: { error: e.message }, status: :unprocessable_entity
    end

    private

    # Falta em agendamento comum entra na régua do cliente (User#restricao_
    # agendamento): ele precisa saber na hora, com o jeito de contestar.
    def avisar_falta(appointment)
      return unless appointment.regular? && appointment.user.present?
      ExpoPushNotifier.new.notify_user(
        appointment.user,
        title: "Registramos uma falta",
        body:  appointment.user.aviso_de_falta(appointment),
        data:  { type: "appointment_no_show", appointment_id: appointment.id }
      )
    rescue => e
      Rails.logger.error("[CheckinsController#no_show] aviso de falta falhou: #{e.message}")
    end

    # Falta desfeita sai da régua do cliente: ele precisa saber.
    def avisar_falta_retirada(appointment)
      return unless appointment.regular? && appointment.user.present?
      ExpoPushNotifier.new.notify_user(
        appointment.user,
        title: "Falta retirada",
        body:  "#{appointment.car_wash.name} retirou a falta do horário das #{appointment.scheduled_at.in_time_zone('America/Sao_Paulo').strftime('%H:%M de %d/%m')}. Ela não conta mais pra você.",
        data:  { type: "appointment_no_show_revertido", appointment_id: appointment.id }
      )
    rescue => e
      Rails.logger.error("[CheckinsController#revert] aviso de falta retirada falhou: #{e.message}")
    end

    def ensure_owner_or_attendant
      unless current_user&.owner? || current_user&.attendant?
        render json: { error: "Acesso negado." }, status: :forbidden
      end
    end

    def load_appointment
      car_wash     = current_car_wash
      @appointment = car_wash.appointments.find(params[:id])
    rescue ActiveRecord::RecordNotFound
      render json: { error: "Agendamento não encontrado." }, status: :not_found
    end

    def serialize_appointment(a, loyalty = nil, loyalty_counts = {})
      phone_last4 = nil
      vehicle     = nil
      loyalty_data = nil

      if a.user.present?
        phone       = a.user.phone.to_s.gsub(/\D/, '')
        phone_last4 = phone.length >= 4 ? phone.last(4) : nil
        # Placa primeiro: é o que o dono usa pra achar o carro no pátio.
        vehicle     = a.user.vehicle_label
        # Sobrescreve display_client com primeiro nome real
        first_name  = (a.user.full_name.presence || a.user.email.split("@").first).split.first.capitalize

        if loyalty && a.user_id.present?
          base_visits = loyalty_counts[a.user_id].to_i
          goal        = loyalty.visits_required
          # Para agendamentos ainda não finalizados, projeta +1 (igual à visão
          # do cliente) — menos a visita com vale, que não conta carimbo.
          com_vale     = a.vale_aplicado.present?
          proj_visits  = a.status == "attended" || com_vale ? base_visits : base_visits + 1
          proj_cycle   = proj_visits % goal
          milestone    = proj_cycle == 0 && !com_vale
          filled       = milestone ? goal : proj_cycle
          loyalty_data = {
            visits:    proj_visits,
            goal:      goal,
            filled:    filled,
            # Esta visita completa o cartão: o cliente ganha o vale pra próxima.
            milestone: milestone,
            reward:    loyalty.reward_description
          }
        end
      end

      # Vale de fidelidade: o aplicado neste atendimento (desconto já no
      # preço, ou brinde a entregar) ou, se não tem, um livre que o dono pode
      # aplicar no balcão.
      vale = a.vale_aplicado
      reward_data = vale && {
        short:       vale.resumo_curto,
        description: vale.description,
        type:        vale.reward_type,
        discount:    a.reward_discount.to_f
      }
      reward_available = nil
      if vale.nil? && a.user_id.present? && a.status == "confirmed" && a.stripe_payment_intent_id.blank?
        livre = LoyaltyReward.disponivel_para(a.user, a.car_wash)
        reward_available = livre && { short: livre.resumo_curto, description: livre.description, type: livre.reward_type }
      end

      # Janela em que o código de conferência aparece pro dono.
      #
      # Era de 5 min antes do horário até 30 min depois, o que errava nas duas
      # pontas: cliente que chega 20 min adiantado — rotina — não tinha código
      # nenhum pra conferir, e em serviço de 60 ou 90 min o código sumia no
      # meio do atendimento, enquanto o painel continuava mostrando o card como
      # em andamento. Justamente quando o dono duplica a conferência.
      #
      # Depois passou a acompanhar o fim previsto + 30 min, e ainda sumia
      # cedo: numa lavagem de 5 min, o atrasado perdia o código aos 35 min —
      # junto com "vaga liberada" —, e se o cliente chegasse o dono não tinha
      # o que conferir. Agora fica enquanto o card está em aberto no dia:
      # meia hora antes da hora marcada até Finalizado/Ausente ou a
      # meia-noite (pendência de dia anterior não confere chegada).
      fim_do_dia = a.scheduled_at.in_time_zone("America/Sao_Paulo").beginning_of_day + 1.day
      show_code = a.status == "confirmed" &&
                  Time.current >= a.scheduled_at - 30.minutes &&
                  Time.current < fim_do_dia

      is_disponivel    = a.disponivel? rescue false
      # Last Minute ou agendamento comum com sinal: o que o cliente já pagou no app.
      pago_no_app      = is_disponivel || a.stripe_payment_intent_id.present?
      prepayment       = pago_no_app ? a.prepayment_amount.to_f : 0
      remaining_amount = pago_no_app ? (a.effective_price - prepayment).round(2) : nil

      {
        id:               a.id,
        date:             a.scheduled_at.strftime("%Y-%m-%d"),
        time:             a.scheduled_at.strftime("%H:%M"),
        scheduled_at:     a.scheduled_at.iso8601,
        duration:         a.service.duration.to_i,
        client:           a.walk_in? ? (a.walk_in_name.presence || "Avulso") : first_name,
        service:          a.service.title,
        service_id:       a.service_id,
        price:            a.effective_price,
        price_original:   a.service.price.to_f,
        price_overridden: a.preco_ajustado?,
        walk_in:          a.walk_in?,
        status:           a.status,
        status_label:     status_label(a.status),
        status_color:     status_color(a.status),
        phone_last4:      phone_last4,
        vehicle:          vehicle,
        plate:            a.placa_do_carro,
        vehicle_model:    a.modelo_do_carro,
        vehicle_check:    a.vehicle_check && { id: a.vehicle_check.id, mode: a.vehicle_check.mode },
        # Ficha obrigatória: o tempo do painel espera a ficha e conta dela.
        # Avulso nasce "attended", então entra pelo walk_in (cancelado não).
        aguardando_ficha: (a.status == "confirmed" || (a.walk_in? && a.status == "attended")) && a.ficha_pendente?,
        servico_desde:    a.servico_desde&.iso8601,
        em_andamento:     a.em_andamento?,
        # Sem ficha até aqui, o card deixa de segurar vaga (só informa, não pede ação).
        libera_vaga_em:   a.libera_vaga_em&.iso8601,
        show_code:        show_code,
        is_disponivel:    is_disponivel,
        prepayment_amount: prepayment,
        remaining_amount:  remaining_amount,
        loyalty:          loyalty_data,
        reward:           reward_data,
        reward_available: reward_available
      }
    end

    def status_label(status)
      { "confirmed" => "Aguardando", "pending_acceptance" => "Aguardando aceite",
        "attended" => "Compareceu", "no_show" => "Não veio", "rejected" => "Recusado" }[status] || status
    end

    def status_color(status)
      { "confirmed" => "yellow", "pending_acceptance" => "yellow",
        "attended" => "green", "no_show" => "red", "rejected" => "red" }[status] || "gray"
    end
  end
end
