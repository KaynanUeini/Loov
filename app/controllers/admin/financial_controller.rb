module Admin
  class FinancialController < Admin::BaseController
    def index
      months     = (params[:months] || 3).to_i
      start_date = months.months.ago.beginning_of_month
      end_date   = Time.current.end_of_month

      base = Appointment
        .disponivel.faturados # atendidos e faltas pagas: a taxa da Loov vale nos dois
        .where(scheduled_at: start_date..end_date)
        .includes(:service, :user)

      car_washes = CarWash.where(id: base.map(&:car_wash_id).uniq).index_by(&:id)
      users      = User.where(id: base.map(&:user_id).compact.uniq).index_by(&:id)

      by_month = base.group_by { |a| a.scheduled_at.strftime("%Y-%m") }
        .transform_values { |appts|
          {
            count:      appts.count,
            volume:     appts.sum { |a| valor_de(a) }.round(2),
            commission: appts.sum { |a| a.commission_amount.to_f }.round(2)
          }
        }

      transactions = base.order(scheduled_at: :desc).map { |a|
        user     = users[a.user_id]
        car_wash = car_washes[a.car_wash_id]
        {
          id:           a.id,
          scheduled_at: a.scheduled_at.strftime("%d/%m/%Y %H:%M"),
          client:       user&.display_name || user&.email&.split("@")&.first&.capitalize || "—",
          service:      a.service&.title,
          car_wash:     car_wash&.name,
          price:        valor_de(a),
          falta_paga:   a.status == "no_show",
          prepayment:   a.prepayment_amount.to_f,
          commission:   a.commission_amount.to_f
        }
      }

      render json: {
        summary: {
          total_volume:     base.sum { |a| valor_de(a) }.round(2),
          total_commission: base.sum { |a| a.commission_amount.to_f }.round(2),
          total_count:      base.count
        },
        by_month:     by_month,
        transactions: transactions
      }
    end

    def export
      months     = 3
      start_date = months.months.ago.beginning_of_month
      end_date   = Time.current.end_of_month

      appointments = Appointment
        .disponivel.faturados # atendidos e faltas pagas: a taxa da Loov vale nos dois
        .where(scheduled_at: start_date..end_date)
        .includes(:service, :user)
        .order(scheduled_at: :desc)

      car_washes = CarWash.where(id: appointments.map(&:car_wash_id).uniq).index_by(&:id)

      require "csv"
      csv = CSV.generate(headers: true) do |row|
        row << ["Data", "Cliente", "Serviço", "Lava-rápido", "Valor", "Pré-pago", "Comissão Loov"]
        appointments.each do |a|
          row << [
            a.scheduled_at.strftime("%d/%m/%Y %H:%M"),
            a.user&.email || "—",
            a.status == "no_show" ? "#{a.service&.title} (#{a.rotulo_falta})" : a.service&.title,
            car_washes[a.car_wash_id]&.name,
            format("%.2f", valor_de(a)),
            format("%.2f", a.prepayment_amount.to_f),
            format("%.2f", a.commission_amount.to_f)
          ]
        end
      end

      send_data csv,
        filename: "loov_financeiro_#{Date.current}.csv",
        type:     "text/csv"
    end
  
    # Números reais do Last Minute nos últimos 30 dias, pra preencher o
    # simulador de receita do Financeiro. "Cobrado" = aceito com pagamento no
    # app (cartão capturado ou Pix pago); "devolvido" = desistência nos 2 min
    # depois do aceite ou "Não fui atendido" que devolveu.
    SIMULADOR_DIAS    = 30
    SIMULADOR_MINIMO  = 20 # abaixo disso o simulador usa os valores de exemplo

    def simulador
      ini = SIMULADOR_DIAS.days.ago
      cobrados = Appointment.disponivel
        .where(scheduled_at: ini..Time.current)
        .where.not(confirmado_em: nil)
        .where.not(stripe_payment_intent_id: nil)
        .where("appointments.prepayment_amount > 0")
        .includes(:service, :nao_atendido)
        .to_a
      devolvidos = cobrados.select do |a|
        (a.status == "cancelled" && a.cancelled_by_role == "client") || a.nao_atendido&.contado?
      end
      validos  = cobrados - devolvidos
      parceiros = cobrados.map(&:car_wash_id).uniq.size
      n = cobrados.size

      render json: {
        dias:              SIMULADOR_DIAS,
        minimo:            SIMULADOR_MINIMO,
        suficiente:        n >= SIMULADOR_MINIMO,
        cobrados:          n,
        devolvidos:        devolvidos.size,
        parceiros:         parceiros,
        ticket:            validos.any? ? (validos.sum(&:effective_price) / validos.size).round(2) : nil,
        lm_por_parceiro_dia: parceiros.positive? ? (n.to_f / parceiros / SIMULADOR_DIAS).round(2) : nil,
        pix_pct:           n.positive? ? (cobrados.count(&:pix?) * 100.0 / n).round(1) : nil,
        devol_pct:         n.positive? ? (devolvidos.size * 100.0 / n).round(1) : nil,
        taxa_pct:          (Appointment::COMMISSION_PCT * 100).round(2),
        app_pct:           (Appointment::PREPAYMENT_PCT * 100).round(2),
        # Taxa que a Loov de fato ficou no período (atendidos e faltas pagas):
        # a conferência do simulador.
        taxa_recebida:     Appointment.disponivel.faturados.where(scheduled_at: ini..Time.current)
                                      .sum(:commission_amount).to_f.round(2)
      }
    end

    private

    # Falta paga: o volume é o que o cliente pagou no app (não veio).
    def valor_de(a)
      a.status == "no_show" ? a.prepayment_amount.to_f : a.effective_price.to_f
    end
  end
end
