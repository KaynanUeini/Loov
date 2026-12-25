module Owner
  class FinancialTrackingController < ApplicationController
    include FinancialPeriod

    # Horário do atendimento em Brasília, pra agrupar por hora/dia/mês.
    # scheduled_at é timestamp SEM fuso guardado em UTC: primeiro diz ao
    # Postgres que o valor é UTC, depois converte. Só "AT TIME ZONE
    # 'America/Sao_Paulo'" lia o valor como se já fosse de Brasília e somava
    # 3h — atendimento das 18h do dia 9 caía no dia 10 no gráfico, e o das 22h
    # do último dia do mês caía no mês seguinte do DRE.
    LOCAL_SCHEDULED_AT = "((scheduled_at AT TIME ZONE 'UTC') AT TIME ZONE 'America/Sao_Paulo')".freeze

    skip_before_action :verify_authenticity_token
    before_action :authenticate_user!
    # Atendente também acessa pra ver/lançar custos (a UI mostra só as
    # linhas de custo pra ele, esconde faturamento/lucro). Owner vê tudo.
    before_action :ensure_owner_or_attendant
    # O detalhe mostra atendimentos e faturamento: só o dono.
    before_action :ensure_owner_only, only: %i[detail last_minute]

    def index
      car_wash = current_user.linked_car_wash
      if car_wash.nil?
        redirect_to root_path, alert: "Você não tem um lava-rápido associado."
        return
      end

      resolve_financial_period!

      @is_year_filter   = params[:period] == "year"
      @is_all_filter    = params[:period] == "all"
      @is_custom_filter = params[:period] == "custom"

      # ── Curto-circuito JSON (app mobile) ───────────────────────────────────
      # Pula toda a computação só-HTML (top services, attendance, demand, etc)
      # quando o caller é o app — economiza 10+ queries por request.
      if request.format.json?
        return render json: build_financial_json(car_wash)
      end

      # ── BASE: atendimentos efetivados e faltas pagas (o que o cliente pagou
      # no app e ficou com o lava-rápido) ─────────────────────────────────────
      base = car_wash.appointments
      .faturados
      .where(scheduled_at: @start_date.beginning_of_day..@end_date.end_of_day)
      .joins(:service)

      base = base.where("services.title = ?", params[:service_filter]) if params[:service_filter].present?

      @appointments       = base
      @total_sales        = @appointments.sum(Appointment::NET_REVENUE_SQL).to_f
      @total_appointments = @appointments.where(status: "attended").count

      if @is_all_filter
        total_years    = (@end_date.year - @start_date.year) + 1
        @average_value = total_years.zero? ? 0.0 : (@total_sales / total_years).round(2)
        @average_label = "Média Anual"
      elsif @is_year_filter || @is_custom_filter
        total_months   = (@end_date.year * 12 + @end_date.month) - (@start_date.year * 12 + @start_date.month) + 1
        @average_value = total_months.zero? ? 0.0 : (@total_sales / total_months).round(2)
        @average_label = "Média Mensal"
      else
        total_days     = (@end_date - @start_date).to_i + 1
        @average_value = total_days.zero? ? 0.0 : (@total_sales / total_days).round(2)
        @average_label = "Média Diária"
      end

      # ── VENDAS POR DIA ─────────────────────────────────────────────────────
      sales_by_day_data = @appointments
      .group(Arel.sql("DATE(#{LOCAL_SCHEDULED_AT})"))
      .select("DATE(#{LOCAL_SCHEDULED_AT}) AS sale_date, COUNT(*) FILTER (WHERE appointments.status = 'attended') AS appointment_count, SUM(#{Appointment::NET_REVENUE_SQL}) AS total_value")
      .order(Arel.sql("DATE(#{LOCAL_SCHEDULED_AT}) ASC"))

      @sales_by_day = (@start_date..@end_date).map do |date|
        entry = sales_by_day_data.find { |e| e.sale_date == date }
        OpenStruct.new(
          sale_date:         date,
          appointment_count: entry&.appointment_count || 0,
          total_value:       entry&.total_value.to_f
          )
      end

      # ── VENDAS POR MÊS ─────────────────────────────────────────────────────
      sales_by_month_data = @appointments
      .group(Arel.sql("DATE_TRUNC('month', #{LOCAL_SCHEDULED_AT})"))
      .select("DATE_TRUNC('month', #{LOCAL_SCHEDULED_AT}) AS period_start, COUNT(*) FILTER (WHERE appointments.status = 'attended') AS appointment_count, SUM(#{Appointment::NET_REVENUE_SQL}) AS total_value")
      .order(Arel.sql("period_start ASC"))

      all_months = []
      m = Date.new(@start_date.year, @start_date.month, 1)
      while m <= Date.new(@end_date.year, @end_date.month, 1)
        all_months << m
        m = m.next_month
      end

      @sales_by_month = all_months.map do |month|
        entry = sales_by_month_data.find { |e| e.period_start == month }
        OpenStruct.new(
          period_start:      month,
          appointment_count: entry&.appointment_count || 0,
          total_value:       entry&.total_value.to_f
          )
      end

      # ── VENDAS POR ANO ─────────────────────────────────────────────────────
      sales_by_year_data = @appointments
      .group(Arel.sql("DATE_TRUNC('year', #{LOCAL_SCHEDULED_AT})"))
      .select("DATE_TRUNC('year', #{LOCAL_SCHEDULED_AT}) AS period_start, COUNT(*) FILTER (WHERE appointments.status = 'attended') AS appointment_count, SUM(#{Appointment::NET_REVENUE_SQL}) AS total_value")
      .order(Arel.sql("period_start ASC"))

      @sales_by_year = (@start_date.year..@end_date.year).map do |year|
        y     = Date.new(year, 1, 1)
        entry = sales_by_year_data.find { |e| e.period_start == y }
        OpenStruct.new(
          period_start:      y,
          appointment_count: entry&.appointment_count || 0,
          total_value:       entry&.total_value.to_f
          )
      end

      # ── AGENDADOS CONFIRMADOS (projeção — linha laranja) ───────────────────
      confirmed_base = car_wash.appointments
      .where(status: "confirmed")
      .where(scheduled_at: @start_date.beginning_of_day..@end_date.end_of_day)
      .joins(:service)

      confirmed_base = confirmed_base.where("services.title = ?", params[:service_filter]) if params[:service_filter].present?

      # ── DADOS DO GRÁFICO ───────────────────────────────────────────────────
      case @granularity
      when "hour"
        sales_by_hour = @appointments
        .group(Arel.sql("DATE(scheduled_at - INTERVAL '3 hours'), EXTRACT(HOUR FROM (scheduled_at - INTERVAL '3 hours'))"))
        .select("DATE(scheduled_at - INTERVAL '3 hours'), EXTRACT(HOUR FROM (scheduled_at - INTERVAL '3 hours')) AS sale_hour, COUNT(*) FILTER (WHERE appointments.status = 'attended') AS appointment_count, SUM(#{Appointment::NET_REVENUE_SQL}) AS total_value")
        .order(Arel.sql("DATE(scheduled_at - INTERVAL '3 hours') ASC, sale_hour ASC"))
        @chart_data = sales_by_hour.map { |e| { date: "#{e.sale_hour.to_i}:00", value: e.total_value.to_f } }

        confirmed_by_hour = confirmed_base
        .group(Arel.sql("DATE(scheduled_at - INTERVAL '3 hours'), EXTRACT(HOUR FROM (scheduled_at - INTERVAL '3 hours'))"))
        .select("DATE(scheduled_at - INTERVAL '3 hours'), EXTRACT(HOUR FROM (scheduled_at - INTERVAL '3 hours')) AS sale_hour, SUM(#{Appointment::NET_REVENUE_SQL}) AS total_value")
        .order(Arel.sql("DATE(scheduled_at - INTERVAL '3 hours') ASC, sale_hour ASC"))
        confirmed_map = confirmed_by_hour.each_with_object({}) { |e, h| h["#{e.sale_hour.to_i}:00"] = e.total_value.to_f }
        @confirmed_chart_data = @chart_data.map { |d| { date: d[:date], value: confirmed_map[d[:date]] || 0 } }
      when "day"
        @chart_data = @sales_by_day.map { |e| { date: e.sale_date.strftime("%d/%m"), value: e.total_value.to_f } }

        confirmed_by_day = confirmed_base
        .group(Arel.sql("DATE(#{LOCAL_SCHEDULED_AT})"))
        .select("DATE(#{LOCAL_SCHEDULED_AT}) AS sale_date, SUM(#{Appointment::NET_REVENUE_SQL}) AS total_value")
        .order(Arel.sql("DATE(#{LOCAL_SCHEDULED_AT}) ASC"))
        confirmed_map = confirmed_by_day.each_with_object({}) { |e, h| h[e.sale_date.strftime("%d/%m")] = e.total_value.to_f }
        @confirmed_chart_data = @chart_data.map { |d| { date: d[:date], value: confirmed_map[d[:date]] || 0 } }

      when "month"
        @chart_data = @sales_by_month.map { |e| { date: (I18n.l(e.period_start, format: "%b/%Y", locale: :"pt-BR") rescue e.period_start.strftime("%m/%Y")), value: e.total_value.to_f } }

        confirmed_by_month = confirmed_base
        .group(Arel.sql("DATE_TRUNC('month', #{LOCAL_SCHEDULED_AT})"))
        .select("DATE_TRUNC('month', #{LOCAL_SCHEDULED_AT}) AS period_start, SUM(#{Appointment::NET_REVENUE_SQL}) AS total_value")
        .order(Arel.sql("period_start ASC"))
        confirmed_map = confirmed_by_month.each_with_object({}) do |e, h|
          label = I18n.l(e.period_start.to_date, format: "%b/%Y", locale: :"pt-BR") rescue e.period_start.strftime("%m/%Y")
          h[label] = e.total_value.to_f
        end
        @confirmed_chart_data = @chart_data.map { |d| { date: d[:date], value: confirmed_map[d[:date]] || 0 } }

      when "year"
        @chart_data = @sales_by_year.map { |e| { date: e.period_start.strftime("%Y"), value: e.total_value.to_f } }

        confirmed_by_year = confirmed_base
        .group(Arel.sql("DATE_TRUNC('year', #{LOCAL_SCHEDULED_AT})"))
        .select("DATE_TRUNC('year', #{LOCAL_SCHEDULED_AT}) AS period_start, SUM(#{Appointment::NET_REVENUE_SQL}) AS total_value")
        .order(Arel.sql("period_start ASC"))
        confirmed_map = confirmed_by_year.each_with_object({}) { |e, h| h[e.period_start.strftime("%Y")] = e.total_value.to_f }
        @confirmed_chart_data = @chart_data.map { |d| { date: d[:date], value: confirmed_map[d[:date]] || 0 } }

      else
        @chart_data           = @sales_by_day.map { |e| { date: e.sale_date.strftime("%d/%m"), value: e.total_value.to_f } }
        @confirmed_chart_data = @chart_data.map { |d| { date: d[:date], value: 0 } }
      end

      # ── TRANSAÇÕES ─────────────────────────────────────────────────────────
      # left_outer_joins para não excluir walk-ins (sem user)
      transactions_query = car_wash.appointments
      .faturados
      .where(scheduled_at: @start_date.beginning_of_day..@end_date.end_of_day)
      .joins(:service)
      .left_outer_joins(:user)
      .order("appointments.scheduled_at DESC")

      transactions_query = transactions_query.where("services.title = ?", params[:service_filter]) if params[:service_filter].present?

      @transactions = transactions_query.map do |a|
        client_name = if a.walk_in?
          a.walk_in_name.presence || "Avulso"
        else
          a.user&.email&.split("@")&.first&.capitalize || "—"
        end
        OpenStruct.new(
          scheduled_at:  a.scheduled_at,
          user_email:    client_name,
          service_title: a.status == "no_show" ? "#{a.service.title} (#{a.rotulo_falta})" : a.service.title,
          service_price: a.status == "no_show" ? a.prepayment_amount.to_f : a.effective_price
          )
      end

      # ── LISTA DE SERVIÇOS PARA FILTRO ──────────────────────────────────────
      @service_options = car_wash.services.pluck(:title).uniq.sort

      # ── DEMANDA POR DIA DA SEMANA ──────────────────────────────────────────
      @demand_by_dow = car_wash.appointments
      .where(status: "attended")
      .group(Arel.sql("EXTRACT(DOW FROM scheduled_at)::int"))
      .order(Arel.sql("EXTRACT(DOW FROM scheduled_at)::int"))
      .count
      .map { |dow, count| { dow: dow, count: count } }

      # ── HEATMAP POR DIA E HORA ─────────────────────────────────────────────
      heatmap_data = car_wash.appointments
      .where(status: "attended")
      .group(
        Arel.sql("EXTRACT(DOW FROM scheduled_at)::int"),
        Arel.sql("EXTRACT(HOUR FROM scheduled_at)::int")
        )
      .count
      @heatmap = heatmap_data.map { |(dow, hour), count| { dow: dow, hour: hour, count: count } }

      # ── SERVIÇOS: RECEITA VS VOLUME ────────────────────────────────────────
      @services_performance = car_wash.appointments
      .where(status: "attended")
      .joins(:service)
      .group("services.title")
      .select("services.title, COUNT(*) AS total_count, SUM(#{Appointment::NET_REVENUE_SQL}) AS total_revenue")
      .order(Arel.sql("total_revenue DESC"))
      .map { |s| { title: s.title, count: s.total_count.to_i, revenue: s.total_revenue.to_f } }

      # ── CLIENTES RECORRENTES VS NOVOS ──────────────────────────────────────
      # Apenas clientes com user_id (exclui walk-ins anônimos)
      client_counts      = car_wash.appointments.where(status: "attended").where.not(user_id: nil).group(:user_id).count
      @recurring_clients = client_counts.count { |_, c| c > 1 }
      @new_clients       = client_counts.count { |_, c| c == 1 }
      @total_clients     = client_counts.size

      # ── TOP 5 CLIENTES ─────────────────────────────────────────────────────
      @top_clients = car_wash.appointments
      .where(status: "attended")
      .where.not(user_id: nil)
      .joins(:user)
      .group("users.email")
      .order(Arel.sql("count_all DESC"))
      .limit(5)
      .count
      .map { |email, count| { email: email.split("@").first.capitalize, count: count } }

      # ── RETENÇÃO — CLIENTES EM RISCO ──────────────────────────────────────
      all_client_last_visit = car_wash.appointments
      .where(status: "attended")
      .where.not(user_id: nil)
      .joins(:user)
      .group("users.email")
      .maximum(:scheduled_at)

      @at_risk_clients = all_client_last_visit
      .select { |_, last| last < 30.days.ago && last > 90.days.ago }
      .sort_by { |_, last| last }
      .first(10)
      .map { |email, last| { cliente: email.split("@").first.capitalize, ultima_visita: last.strftime("%d/%m/%Y"), dias_ausente: (Time.current - last).to_i / 1.day } }

      @lost_clients = all_client_last_visit.count { |_, last| last < 90.days.ago }

      # ── CRESCIMENTO DE BASE ────────────────────────────────────────────────
      first_visits = car_wash.appointments
      .where(status: "attended")
      .where.not(user_id: nil)
      .joins(:user)
      .group("users.id")
      .minimum(:scheduled_at)

      @new_clients_by_month = first_visits
      .group_by { |_, d| d.strftime("%Y-%m") }
      .map { |month, entries| { mes: month, novos_clientes: entries.count } }
      .sort_by { |e| e[:mes] }
      .last(6)

      @prev_month_new = first_visits.count { |_, d| d >= 60.days.ago && d < 30.days.ago }
      @this_month_new = first_visits.count { |_, d| d >= 30.days.ago }
      @growth_rate    = @prev_month_new > 0 ? (((@this_month_new.to_f / @prev_month_new) - 1) * 100).round(1) : nil

      # ── EXPORT CSV ────────────────────────────────────────────────────────
      if params[:format] == "csv"
        send_data generate_csv(@transactions),
        filename:    "transacoes_#{Date.current}.csv",
        type:        "text/csv"
        return
      end

      # ── TAXA DE COMPARECIMENTO (para app mobile) ───────────────────────────
      # Total de agendamentos no período excluindo apenas cancelados/rejeitados
      total_in_period = car_wash.appointments
        .where(scheduled_at: @start_date.beginning_of_day..@end_date.end_of_day)
        .where(status: %w[attended no_show confirmed])
        .count

      @attendance = {
        attended: @total_appointments,
        total:    total_in_period,
        rate:     total_in_period > 0 ? (@total_appointments.to_f / total_in_period * 100).round(1) : 0.0
      }

      # JSON já saiu acima via curto-circuito; aqui só HTML.
      respond_to do |format|
        format.html   # renderiza view erb normalmente
      end
    end

    # ── Detalhe de uma barra do gráfico ───────────────────────────────────
    # GET /owner/financial_tracking/detail.json?key=2026-11-16 (dia),
    # key=2026-11-16T14 (hora) ou key=2026-11 (mês), com os mesmos params de
    # período da tela pra recortar igual ao gráfico. Responde o que justifica
    # o número: os atendimentos que entraram e as linhas de custo, na mesma
    # fração que o gráfico usa (o custo do mês dividido pelos dias, ou pelas
    # horas), pra conta bater com a barra.
    def detail
      car_wash = current_user.linked_car_wash
      return render(json: { error: "Sem lava-rápido." }, status: :not_found) unless car_wash

      resolve_financial_period!
      zona = Time.find_zone("America/Sao_Paulo")
      key  = params[:key].to_s

      case key
      when /\A(\d{4})-(\d{2})-(\d{2})T(\d{2})\z/
        dia    = Date.new($1.to_i, $2.to_i, $3.to_i)
        inicio = zona.local(dia.year, dia.month, dia.day, $4.to_i)
        fim    = inicio + 1.hour
        tipo   = "hour"
        rotulo = "#{dia.strftime('%d/%m')} · #{format('%02dh', $4.to_i)} às #{format('%02dh', ($4.to_i + 1) % 24)}"
        meses  = [[dia.year, dia.month, 1.0 / (Time.days_in_month(dia.month, dia.year) * 24)]]
      when /\A(\d{4})-(\d{2})-(\d{2})\z/
        dia    = Date.new($1.to_i, $2.to_i, $3.to_i)
        inicio = zona.local(dia.year, dia.month, dia.day)
        fim    = inicio + 1.day
        tipo   = "day"
        rotulo = "#{%w[Domingo Segunda Terça Quarta Quinta Sexta Sábado][dia.wday]}, #{dia.strftime('%d/%m')}"
        meses  = [[dia.year, dia.month, 1.0 / Time.days_in_month(dia.month, dia.year)]]
      when /\A(\d{4})-(\d{2})\z/
        mes    = Date.new($1.to_i, $2.to_i, 1)
        # Recorta no período da tela, como o gráfico (intervalo personalizado
        # pode começar ou terminar no meio do mês).
        de     = [mes, @start_date].max
        ate    = [mes.end_of_month, @end_date].min
        inicio = zona.local(de.year, de.month, de.day)
        fim    = zona.local(ate.year, ate.month, ate.day) + 1.day
        tipo   = "month"
        rotulo = "#{MonthlyCost::MONTH_NAMES[mes.month - 1]} #{mes.year}"
        meses  = [[mes.year, mes.month, 1.0]]
      else
        return render(json: { error: "Período inválido." }, status: :unprocessable_entity)
      end

      atendidos = car_wash.appointments
        .faturados
        .where(scheduled_at: inicio.utc..(fim.utc - 1.second))
        .includes(:service, :user)
        .order(:scheduled_at)
        .to_a

      lista = atendidos.map do |a|
        falta    = a.status == "no_show"
        # Falta paga: o bruto é o que o cliente pagou no app.
        bruto    = falta ? a.prepayment_amount.to_f : (a.price_override || a.service&.price).to_f
        comissao = a.commission_amount.to_f
        pagamento = a.taxa_pagamento.to_f
        tags = []
        tags << a.rotulo_falta    if falta
        tags << "Avulso"          if a.walk_in?
        tags << "Last Minute"     if a.disponivel?
        tags << "Hora Off"        if a.preco_tipo == "off"
        tags << "Hora Pico"       if a.preco_tipo == "pico"
        tags << "Vale fidelidade" if a.reward_discount.to_f.positive?
        {
          id:         a.id,
          when:       a.scheduled_at.in_time_zone(zona).strftime(tipo == "month" ? "%d/%m %H:%M" : "%H:%M"),
          client:     a.display_client,
          service:    falta ? "#{a.service&.title} · #{a.rotulo_falta.downcase}" : a.service&.title,
          gross:      bruto.round(2),
          # Quanto o vale de fidelidade abateu: o preço já vem com o desconto
          # (serviço grátis entra como R$ 0,00), isto só explica a conta.
          reward:     a.reward_discount.to_f.round(2),
          commission: comissao.round(2),
          # Taxa do pagamento (Stripe), também só no Last Minute.
          payment_fee: pagamento.round(2),
          value:      (bruto - comissao - pagamento).round(2),
          tags:       tags
        }
      end

      receita = lista.sum { |x| x[:value] }.round(2)
      servicos = lista.group_by { |x| x[:service] }.map do |titulo, xs|
        { title: titulo, count: xs.size, revenue: xs.sum { |x| x[:value] }.round(2) }
      end.sort_by { |x| -x[:revenue] }

      linhas = []
      meses.each do |(ano, m, fracao)|
        mc = car_wash.monthly_costs.includes(:custom_cost_lines).find_by(year: ano, month: m)
        next unless mc
        padrao = [
          ["Aluguel", mc.rent, "fixed"], ["Salários", mc.salaries, "fixed"], ["Contas", mc.utilities, "fixed"],
          ["Água", mc.water, "fixed"], ["Luz", mc.electricity, "fixed"], ["Outros fixos", mc.other_fixed, "fixed"],
          ["Produtos", mc.products, "variable"], ["Manutenção", mc.maintenance, "variable"], ["Outros variáveis", mc.other_variable, "variable"]
        ]
        extras = mc.custom_cost_lines.sort_by { |l| [l.position.to_i, l.id] }.map { |l| [l.name, l.amount, l.cost_type] }
        (padrao + extras).each do |(nome, valor, natureza)|
          v = valor.to_f
          next unless v.positive?
          linhas << { name: nome, kind: natureza, month_amount: v.round(2), amount: (v * fracao).round(2), bruto: v * fracao }
        end
      end
      linhas = linhas.each_with_index.sort_by { |l, i| [l[:kind] == "fixed" ? 0 : 1, i] }.map(&:first)
      # Soma sem arredondar linha a linha, como o gráfico (senão sobra centavo).
      custo = linhas.sum { |l| l[:bruto] }.round(2)
      linhas.each { |l| l.delete(:bruto) }
      lucro = (receita - custo).round(2)

      nota =
        if linhas.empty?
          "Nenhum custo lançado para este mês. Sem os custos, o lucro aparece maior do que é."
        elsif tipo == "day"
          "Os custos são lançados por mês. Cada dia leva a sua parte: o valor do mês dividido pelos #{Time.days_in_month(meses[0][1], meses[0][0])} dias."
        elsif tipo == "hour"
          "Os custos são lançados por mês. Cada hora leva a sua parte: o valor do mês dividido pelos dias e pelas 24 horas."
        else
          "Custos lançados para o mês inteiro."
        end

      render json: {
        key: key, granularity: tipo, label: rotulo,
        revenue: receita, cost: custo, profit: lucro,
        margin: receita.positive? ? (lucro / receita * 100).round(1) : nil,
        appointments: lista, services: servicos,
        cost_lines: linhas, cost_note: nota
      }
    end

    # GET /owner/financial_tracking/last_minute?period=... — os pedidos que
    # formam a conta do Last Minute no período (lavagens feitas e faltas
    # pagas), um por um: total, pago no app, taxas e o que fica com o dono.
    def last_minute
      car_wash = current_user.linked_car_wash
      return render(json: { error: "Sem lava-rápido." }, status: :not_found) unless car_wash

      resolve_financial_period!
      zona = Time.find_zone("America/Sao_Paulo")
      pedidos = car_wash.appointments.faturados.where(appointment_type: "disponivel")
        .where(scheduled_at: @start_date.beginning_of_day..@end_date.end_of_day)
        .includes(:service, :user).order(scheduled_at: :desc)

      render json: { orders: pedidos.map { |a|
        pago, loov, pagamento = a.prepayment_amount.to_f, a.commission_amount.to_f, a.taxa_pagamento.to_f
        {
          id: a.id, when: a.scheduled_at.in_time_zone(zona).strftime("%d/%m %H:%M"),
          client: a.display_client, service: a.service&.title, no_show: a.status == "no_show",
          total: (a.price_override || a.service&.price).to_f.round(2), prepaid: pago.round(2),
          loov: loov.round(2), payment: pagamento.round(2), net_app: (pago - loov - pagamento).round(2)
        }
      } }
    end

    private

    def ensure_owner_only
      return if current_user&.owner?
      render json: { error: "Só o dono vê o detalhe do faturamento." }, status: :forbidden
    end

    def ensure_owner_or_attendant
      unless current_user&.owner? || current_user&.attendant?
        if request.format.json?
          render json: { error: "Acesso negado." }, status: :forbidden
        else
          redirect_to root_path, alert: "Acesso restrito."
        end
      end
    end

    def generate_csv(transactions)
      require "csv"
      CSV.generate(headers: true) do |csv|
        csv << ["Data", "Horário", "Cliente", "Serviço", "Valor (R$)"]
        transactions.each do |t|
          csv << [
            t.scheduled_at.strftime("%d/%m/%Y"),
            t.scheduled_at.strftime("%H:%M"),
            t.user_email,
            t.service_title,
            format("%.2f", t.service_price.to_f)
          ]
        end
      end
    end

    # ── JSON shape v2 — otimizado: bulk-fetch + group_by SQL ───────────────
    # Roda numa quantidade pequena e constante de queries (≈5) independente
    # do tamanho do período. Antes era O(N) com N = dias no período.

    def build_financial_json(car_wash)
      cost_lookup       = build_cost_lookup(car_wash)
      revenue_in_period = revenue_sum_in_range(car_wash, @start_date, @end_date)
      open_revenue      = open_revenue_sum_in_range(car_wash, @start_date, @end_date)
      costs             = costs_for_range_fast(@start_date, @end_date, cost_lookup)
      profit            = revenue_in_period - costs[:total]
      margin            = revenue_in_period > 0 ? ((profit / revenue_in_period) * 100).round(1) : nil

      previous    = build_previous_comparison(car_wash, cost_lookup, revenue_in_period, profit)
      chart       = build_chart_series_fast(car_wash, @start_date, @end_date, @granularity, cost_lookup)
      monthly_dre = build_monthly_dre_fast(car_wash, cost_lookup)
      trailing    = build_trailing_12m(monthly_dre)

      {
        period:        params[:period] || "month",
        period_label:  build_period_label(@start_date, @end_date, params[:period]),
        start_date:    @start_date.iso8601,
        end_date:      @end_date.iso8601,
        granularity:   @granularity,
        kpis: {
          revenue:      revenue_in_period.round(2),
          open_revenue: open_revenue.round(2),
          costs:        costs,
          profit:       profit.round(2),
          margin:       margin
        },
        previous:      previous,
        operation:     build_operation(car_wash),
        chart:         chart,
        monthly_dre:   monthly_dre,
        trailing_12m:  trailing
      }
    end

    # Como o dinheiro do período entrou — o que a tela não mostra em outro
    # lugar: quantos atendimentos, ticket médio, o serviço que mais rende e
    # quanto veio do Last Minute. Três consultas sobre os atendimentos feitos.
    def build_operation(car_wash)
      base = car_wash.appointments
        .where(status: "attended")
        .where(scheduled_at: @start_date.beginning_of_day..@end_date.end_of_day)
        .joins(:service)
      count   = base.count
      revenue = count.zero? ? 0.0 : base.sum(Appointment::NET_REVENUE_SQL).to_f
      top     = count.zero? ? nil : base.group("services.title").sum(Appointment::NET_REVENUE_SQL).max_by { |_, v| v.to_f }
      lm      = base.where(appointment_type: "disponivel")
      lm_count = count.zero? ? 0 : lm.count
      lm_rev   = lm_count.zero? ? 0.0 : lm.sum(Appointment::NET_REVENUE_SQL).to_f
      # Taxa Loov: 5% do total de cada Last Minute, descontada da parte que o
      # cliente pagou no app; a taxa do pagamento (Stripe) também sai dela.
      # Agendamento comum não paga taxa.
      taxa     = lm_count.zero? ? 0.0 : lm.sum(:commission_amount).to_f
      stripe   = lm_count.zero? ? 0.0 : lm.sum(:taxa_pagamento).to_f
      pago_app = lm_count.zero? ? 0.0 : lm.sum(:prepayment_amount).to_f
      # Valor cheio dos pedidos que pagaram taxa: a base dos 5% e dos 35%.
      # Mostrar só o líquido das lavagens feitas fazia a conta parecer errada.
      bruto_lm = lm_count.zero? ? 0.0 : lm.sum(Appointment::GROSS_PRICE_SQL).to_f
      # Faltas pagas: entram no faturamento (não no ticket médio, que é de
      # atendimento). As do Last Minute também pagam a taxa da Loov.
      faltas      = car_wash.appointments.faltas_pagas
        .where(scheduled_at: @start_date.beginning_of_day..@end_date.end_of_day)
      faltas_n    = faltas.count
      faltas_rec  = faltas_n.zero? ? 0.0 : faltas.sum(Appointment::FALTA_NET_SQL).to_f
      faltas_lm   = faltas.where(appointment_type: "disponivel")
      taxa       += faltas_lm.sum(:commission_amount).to_f if faltas_n.positive?
      stripe     += faltas_lm.sum(:taxa_pagamento).to_f if faltas_n.positive?
      pago_app   += faltas_lm.sum(:prepayment_amount).to_f if faltas_n.positive?
      bruto_lm   += faltas_lm.joins(:service).sum(Appointment::GROSS_PRICE_SQL).to_f if faltas_n.positive?
      faltas_lm_n = faltas_n.zero? ? 0 : faltas_lm.count
      {
        attended:   count,
        # Só o dos atendimentos: com as faltas pagas, a tela mostra a soma
        # (atendimentos + faltas = realizado) pra conta fechar à vista.
        revenue:    revenue.round(2),
        avg_ticket: count.positive? ? (revenue / count).round(2) : nil,
        top_service: top && {
          title:   top[0],
          revenue: top[1].to_f.round(2),
          share:   revenue.positive? ? (top[1].to_f / revenue * 100).round(1) : nil
        },
        last_minute: {
          count:   lm_count,
          revenue: lm_rev.round(2),
          share:   revenue.positive? ? (lm_rev / revenue * 100).round(1) : nil
        },
        no_show_paid: {
          count:   faltas_n,
          revenue: faltas_rec.round(2)
        },
        loov_fee: {
          pct:      (Appointment::COMMISSION_PCT * 100).round,
          total:    taxa.round(2),
          gross:    bruto_lm.round(2),
          no_shows: faltas_lm_n,
          prepaid:  pago_app.round(2),
          payment:  stripe.round(2),
          net_app:  (pago_app - taxa - stripe).round(2)
        }
      }
    end

    # Comparação com o período anterior. Um lucro sozinho não responde a
    # pergunta que o dono realmente faz, que é "melhorei?".
    #
    # O cuidado que decide se isso ajuda ou atrapalha: comparar período CORRIDO
    # com período FECHADO mente. No dia 5 de agosto, agosto inteiro contra
    # julho inteiro sugere um colapso de 85% que é só o mês não ter acontecido
    # ainda. Então quando o período atual ainda está rodando, o anterior é
    # truncado no mesmo número de dias — dia 1 a 5 contra dia 1 a 5.
    def build_previous_comparison(car_wash, cost_lookup, current_revenue, current_profit)
      prev_start, prev_end, parcial = FinancialReport.previous_window(params[:period], @start_date, @end_date)
      return nil if prev_start.nil?

      prev_revenue = revenue_sum_in_range(car_wash, prev_start, prev_end)
      prev_costs   = costs_for_range_fast(prev_start, prev_end, cost_lookup)
      prev_profit  = prev_revenue - prev_costs[:total]

      {
        start_date:   prev_start.iso8601,
        end_date:     prev_end.iso8601,
        # Diz pro app que a comparação é "até o mesmo dia", pra ele poder
        # rotular. Sem isso o dono não sabe que está vendo recorte.
        partial:      parcial,
        revenue:      prev_revenue.round(2),
        costs_total:  prev_costs[:total].round(2),
        profit:       prev_profit.round(2),
        # Percentual só quando a base é positiva. Variação percentual sobre
        # zero é divisão por zero, e sobre prejuízo dá sinal invertido
        # ("+300%" saindo de -100 pra 200 não comunica nada). Nesses casos o
        # app cai na diferença absoluta, que sempre faz sentido.
        profit_delta:     (current_profit - prev_profit).round(2),
        profit_delta_pct: prev_profit > 0 ? (((current_profit - prev_profit) / prev_profit) * 100).round(1) : nil,
        revenue_delta:     (current_revenue - prev_revenue).round(2),
        revenue_delta_pct: prev_revenue > 0 ? (((current_revenue - prev_revenue) / prev_revenue) * 100).round(1) : nil
      }
    end

    # Carrega TODOS os monthly_costs relevantes (período + 12 meses pra DRE)
    # numa única query e retorna um hash { [year, month] => MonthlyCost }.
    def build_cost_lookup(car_wash)
      trailing_start_year = 12.months.ago.year
      max_year            = [@end_date.year, Date.current.year].max
      car_wash.monthly_costs
        .where(year: trailing_start_year..max_year)
        .index_by { |c| [c.year, c.month] }
    end

    def revenue_sum_in_range(car_wash, start_date, end_date)
      car_wash.appointments
        .faturados
        .where(scheduled_at: start_date.beginning_of_day..end_date.end_of_day)
        .joins(:service)
        .sum(Appointment::NET_REVENUE_SQL).to_f
    end

    def open_revenue_sum_in_range(car_wash, start_date, end_date)
      period_end = end_date.end_of_day
      return 0.0 if period_end < Time.current
      effective_from = [start_date.beginning_of_day, Time.current].max
      car_wash.appointments
        .where(status: "confirmed")
        .where(scheduled_at: effective_from..period_end)
        .joins(:service)
        .sum(Appointment::NET_REVENUE_SQL).to_f
    end

    # Itera por MÊS (não por dia) usando lookup em memória — bem mais rápido
    # que find_by por dia. Para período curto (week/day) ainda é 1-2 iterações.
    def costs_for_range_fast(start_date, end_date, cost_lookup)
      fixed    = 0.0
      variable = 0.0
      sem_custos = []
      cursor   = start_date.beginning_of_month
      while cursor <= end_date
        month_start_in_range = [cursor, start_date].max
        month_end_in_range   = [cursor.end_of_month, end_date].min
        days_overlap         = (month_end_in_range - month_start_in_range).to_i + 1
        days_in_month        = Date.new(cursor.year, cursor.month, -1).day
        mc = cost_lookup[[cursor.year, cursor.month]]
        # Mês sem custo lançado (e que já começou): o lucro dele aparece maior
        # do que é, e a tela avisa em vez de mostrar "100% de margem".
        if (mc.nil? || (mc.total_fixed.to_f + mc.total_variable.to_f).zero?) && cursor <= Date.current
          sem_custos << { ano: cursor.year, mes: cursor.month, rotulo: "#{MonthlyCost::MONTH_NAMES[cursor.month - 1].downcase} de #{cursor.year}" }
        end
        if mc && days_in_month > 0
          fraction = days_overlap.to_f / days_in_month
          fixed    += mc.total_fixed.to_f    * fraction
          variable += mc.total_variable.to_f * fraction
        end
        cursor = cursor.next_month
      end
      {
        fixed:    fixed.round(2),
        variable: variable.round(2),
        total:    (fixed + variable).round(2),
        sem_custos: sem_custos
      }
    end

    def build_chart_series_fast(car_wash, start_date, end_date, granularity, cost_lookup)
      case granularity
      when "hour"
        build_hourly_chart_fast(car_wash, start_date, cost_lookup)
      when "month", "year"
        build_monthly_chart_fast(car_wash, start_date, end_date, cost_lookup)
      else
        build_daily_chart_fast(car_wash, start_date, end_date, cost_lookup)
      end
    end

    def build_hourly_chart_fast(car_wash, day, cost_lookup)
      raw = car_wash.appointments
        .faturados
        .where(scheduled_at: day.beginning_of_day..day.end_of_day)
        .joins(:service)
        .group(Arel.sql("EXTRACT(HOUR FROM (#{LOCAL_SCHEDULED_AT}))"))
        .sum(Appointment::NET_REVENUE_SQL)
      rev_by_hour = raw.each_with_object({}) { |(k, v), h| h[k.to_i] = v.to_f }

      mc            = cost_lookup[[day.year, day.month]]
      days_in_month = Date.new(day.year, day.month, -1).day.to_f
      hourly_cost   = mc ? (mc.total.to_f / days_in_month / 24.0) : 0.0

      (0..23).map do |h|
        rev = rev_by_hour[h] || 0.0
        {
          key:     "#{day.iso8601}T#{format('%02d', h)}",
          label:   format("%02dh", h),
          revenue: rev.round(2),
          cost:    hourly_cost.round(2),
          profit:  (rev - hourly_cost).round(2)
        }
      end
    end

    def build_daily_chart_fast(car_wash, start_date, end_date, cost_lookup)
      raw = car_wash.appointments
        .faturados
        .where(scheduled_at: start_date.beginning_of_day..end_date.end_of_day)
        .joins(:service)
        .group(Arel.sql("DATE(#{LOCAL_SCHEDULED_AT})"))
        .sum(Appointment::NET_REVENUE_SQL)
      rev_by_day = raw.each_with_object({}) do |(k, v), h|
        date = k.is_a?(String) ? Date.parse(k) : k.to_date
        h[date] = v.to_f
      end

      (start_date..end_date).map do |day|
        mc            = cost_lookup[[day.year, day.month]]
        days_in_month = Date.new(day.year, day.month, -1).day.to_f
        daily_cost    = mc ? (mc.total.to_f / days_in_month) : 0.0
        rev           = rev_by_day[day] || 0.0
        {
          key:     day.iso8601,
          label:   day.strftime("%d/%m"),
          revenue: rev.round(2),
          cost:    daily_cost.round(2),
          profit:  (rev - daily_cost).round(2)
        }
      end
    end

    def build_monthly_chart_fast(car_wash, start_date, end_date, cost_lookup)
      raw = car_wash.appointments
        .faturados
        .where(scheduled_at: start_date.beginning_of_day..end_date.end_of_day)
        .joins(:service)
        .group(Arel.sql("DATE_TRUNC('month', #{LOCAL_SCHEDULED_AT})"))
        .sum(Appointment::NET_REVENUE_SQL)
      rev_by_month = raw.each_with_object({}) do |(k, v), h|
        date = k.is_a?(String) ? Date.parse(k) : k.to_date
        h[[date.year, date.month]] = v.to_f
      end

      buckets = []
      cursor  = start_date.beginning_of_month
      while cursor <= end_date
        mc         = cost_lookup[[cursor.year, cursor.month]]
        month_cost = mc&.total.to_f
        rev        = rev_by_month[[cursor.year, cursor.month]] || 0.0
        buckets << {
          key:     cursor.strftime("%Y-%m"),
          label:   MonthlyCost::MONTH_NAMES[cursor.month - 1][0..2],
          revenue: rev.round(2),
          cost:    month_cost.round(2),
          profit:  (rev - month_cost).round(2)
        }
        cursor = cursor.next_month
      end
      buckets
    end

    def build_monthly_dre_fast(car_wash, cost_lookup)
      window_start = 11.months.ago.beginning_of_month
      window_end   = Date.current.end_of_month

      rev_raw = car_wash.appointments
        .faturados
        .where(scheduled_at: window_start.beginning_of_day..window_end.end_of_day)
        .joins(:service)
        .group(Arel.sql("DATE_TRUNC('month', #{LOCAL_SCHEDULED_AT})"))
        .sum(Appointment::NET_REVENUE_SQL)
      rev_by_month = rev_raw.each_with_object({}) do |(k, v), h|
        date = k.is_a?(String) ? Date.parse(k) : k.to_date
        h[[date.year, date.month]] = v.to_f
      end

      open_raw = car_wash.appointments
        .where(status: "confirmed")
        .where("scheduled_at >= ?", Time.current)
        .where(scheduled_at: Time.current..window_end.end_of_day)
        .joins(:service)
        .group(Arel.sql("DATE_TRUNC('month', #{LOCAL_SCHEDULED_AT})"))
        .sum(Appointment::NET_REVENUE_SQL)
      open_by_month = open_raw.each_with_object({}) do |(k, v), h|
        date = k.is_a?(String) ? Date.parse(k) : k.to_date
        h[[date.year, date.month]] = v.to_f
      end

      (0..11).map do |i|
        date  = i.months.ago
        year  = date.year
        month = date.month
        cost  = cost_lookup[[year, month]]

        revenue      = rev_by_month[[year, month]]  || 0.0
        open_revenue = open_by_month[[year, month]] || 0.0

        fixed      = cost&.total_fixed.to_f
        variable   = cost&.total_variable.to_f
        total_cost = fixed + variable
        profit     = revenue - total_cost
        # Mês sem custo lançado não tem margem: seria 100% e entraria na média.
        margin     = revenue > 0 && total_cost.positive? ? ((profit / revenue) * 100).round(1) : nil

        {
          year:            year,
          month:           month,
          label:           "#{MonthlyCost::MONTH_NAMES[month - 1]} #{year}",
          short_label:     "#{MonthlyCost::MONTH_NAMES[month - 1][0..2]}/#{year.to_s[-2..]}",
          revenue:         revenue.round(2),
          open_revenue:    open_revenue.round(2),
          fixed_cost:      fixed.round(2),
          variable_cost:   variable.round(2),
          total_cost:      total_cost.round(2),
          profit:          profit.round(2),
          margin:          margin,
          has_cost_record: cost.present?
        }
      end.reverse
    end

    def build_trailing_12m(monthly_dre)
      revenue    = monthly_dre.sum { |m| m[:revenue] }
      total_cost = monthly_dre.sum { |m| m[:total_cost] }
      profit     = revenue - total_cost
      margins    = monthly_dre.map { |m| m[:margin] }.compact
      avg_margin = margins.any? ? (margins.sum.to_f / margins.size).round(1) : nil
      {
        revenue:     revenue.round(2),
        total_cost:  total_cost.round(2),
        profit:      profit.round(2),
        avg_margin:  avg_margin,
        sparkline:   monthly_dre.map { |m| m[:margin] || 0 }
      }
    end
  end
end
