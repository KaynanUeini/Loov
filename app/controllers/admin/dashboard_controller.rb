module Admin
  class DashboardController < Admin::BaseController
    # O painel tem a própria navegação (barra lateral no computador, abas no
    # celular): sem o layout do site, que punha a barra de cima por cima dela.
    layout false

    def index
    end

    def stats
      today_start = Time.current.beginning_of_day
      today_end   = Time.current.end_of_day
      month_start = Time.current.beginning_of_month
      month_end   = Time.current.end_of_month

      commission_month = Appointment
        .disponivel.faturados # atendidos e faltas pagas: a taxa da Loov vale nos dois
        .where(scheduled_at: month_start..month_end)
        .sum(:commission_amount).to_f

      commission_total = Appointment
        .disponivel.faturados # atendidos e faltas pagas: a taxa da Loov vale nos dois
        .sum(:commission_amount).to_f

      render json: {
        users: {
          total:     User.count,
          clients:   User.where(role: "client").count,
          owners:    User.where(role: "owner").count,
          attendants: User.where(role: "attendant").count,
          blocked:   User.where.not(blocked_at: nil).count,
          new_today: User.where(created_at: today_start..today_end).count
        },
        car_washes: {
          total:    CarWash.count,
          active:   CarWash.where(active: true).count,
          inactive: CarWash.where(active: false).count
        },
        appointments: {
          today:          Appointment.where(scheduled_at: today_start..today_end).where.not(status: "cancelled").count,
          attended_today: Appointment.where(scheduled_at: today_start..today_end).where(status: "attended").count,
          this_month:     Appointment.where(scheduled_at: month_start..month_end).where.not(status: "cancelled").count,
          pending:        Appointment.where(status: "pending_acceptance").count
        },
        financial: {
          commission_month: commission_month.round(2),
          commission_total: commission_total.round(2)
        },
        support: {
          open:        SupportTicket.where(status: "open").count,
          in_progress: SupportTicket.where(status: "in_progress").count,
          pending:     SupportTicket.where(status: %w[open in_progress]).count
        },
        # O que pede ação do admin agora, no topo da Visão geral.
        pendencias: pendencias,
        # Números da rede no mês e a comissão dos últimos 6 meses.
        rede: rede(month_start, today_start, today_end, commission_month)
      }
    end

    def activity
      appointments = Appointment
        .order(created_at: :desc)
        .limit(50)
        .includes(:service, :user)

      users     = User.where(id: appointments.map(&:user_id).compact.uniq).index_by(&:id)
      car_washes = CarWash.where(id: appointments.map(&:car_wash_id).uniq).index_by(&:id)
      services  = Service.where(id: appointments.map(&:service_id).uniq).index_by(&:id)

      render json: appointments.map { |a|
        user      = users[a.user_id]
        car_wash  = car_washes[a.car_wash_id]
        service   = services[a.service_id]
        {
          id:           a.id,
          status:       a.status,
          type:         a.appointment_type,
          client:       a.walk_in? ? (a.walk_in_name || "Avulso") : (user&.display_name || user&.email&.split("@")&.first&.capitalize || "—"),
          service:      service&.title,
          car_wash:     car_wash&.name,
          scheduled_at: a.scheduled_at&.strftime("%d/%m %H:%M"),
          scheduled_iso: a.scheduled_at&.iso8601,
          created_at:   a.created_at.strftime("%d/%m %H:%M"),
          price:        a.effective_price.to_f,
          commission:   a.commission_amount.to_f
        }
      }
    end

    private

    def pendencias
      aguardando = Appointment.pending_acceptance.where("acceptance_expires_at > ?", Time.current)
      abertos    = SupportTicket.where(status: %w[open in_progress])
      contestado = NaoAtendido.where(status: "contestado")
      exemplo    = contestado.order(:created_at).first
      {
        # Pedidos do Last Minute esperando o dono aceitar (3 min cada).
        last_minute:          aguardando.count,
        last_minute_vence_em: aguardando.minimum(:acceptance_expires_at)&.then { |t| [(t - Time.current).to_i, 0].max },
        suporte:              abertos.count,
        suporte_com_rascunho: abertos.where.not(agent_draft: [nil, ""]).where(agent_sent: false).count,
        # "Não fui atendido" com o dono discordando: a equipe decide.
        nao_atendidos:        contestado.count,
        nao_atendido_exemplo: exemplo && { loja: exemplo.car_wash&.name, valor: exemplo.valor.to_f }
      }
    end

    def rede(month_start, today_start, today_end, commission_month)
      hoje      = Appointment.where(scheduled_at: today_start..today_end)
      mes       = Appointment.where(scheduled_at: month_start..month_start.end_of_month)
      lm_mes    = mes.disponivel.attended
      atendidos = mes.attended.joins(:service)
      n_atend   = atendidos.count
      # Faltas dos agendamentos comuns nos últimos 30 dias, sobre os que
      # tinham que acontecer (atendidos + faltas).
      janela      = Appointment.regular.where(scheduled_at: 30.days.ago..Time.current)
      faltas      = janela.no_show.count
      base_faltas = faltas + janela.attended.count
      # Mês anterior até o mesmo dia: corrido contra corrido. No dia 5,
      # comparar com o mês passado inteiro sugeriria uma queda que não houve.
      prev_ini = (month_start - 1.day).beginning_of_month
      prev_fim = [prev_ini + (Time.current - month_start), prev_ini.end_of_month].min
      com_prev = Appointment.disponivel.faturados.where(scheduled_at: prev_ini..prev_fim).sum(:commission_amount).to_f
      seis = (0..5).map do |i|
        ini = (month_start - i.months).beginning_of_month
        { mes: MonthlyCost::MONTH_NAMES[ini.month - 1][0, 3].upcase,
          valor: Appointment.disponivel.faturados.where(scheduled_at: ini..ini.end_of_month).sum(:commission_amount).to_f.round(2) }
      end.reverse
      {
        hoje_total:     hoje.where.not(status: %w[cancelled rejected]).count,
        hoje_atendidos: hoje.attended.count,
        lavas_semana:   CarWash.where(created_at: Time.current.beginning_of_week..Time.current).count,
        lm_mes:         lm_mes.count,
        lm_volume:      lm_mes.joins(:service).sum(Appointment::GROSS_PRICE_SQL).to_f.round(2),
        faltas_pct:     base_faltas.positive? ? (faltas * 100.0 / base_faltas).round(1) : nil,
        ticket_medio:   n_atend.positive? ? (atendidos.sum(Appointment::GROSS_PRICE_SQL).to_f / n_atend).round(2) : nil,
        comissao_delta: com_prev.positive? ? ((commission_month - com_prev) / com_prev * 100).round(1) : nil,
        comissao_6m:    seis
      }
    end
  end
end
