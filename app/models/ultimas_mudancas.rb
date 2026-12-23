# "Últimas mudanças" do painel do dono (coluna da direita no computador): o
# que saiu da agenda nas últimas horas e para onde foi o dinheiro em cada
# caso. Cancelamentos, desistências do Last Minute, recusas, pedidos que
# expiraram sem resposta, faltas e faltas desfeitas.
#
# Só leitura: monta a lista a partir dos próprios agendamentos, sem tabela de
# histórico. Cada item traz a hora da mudança (updated_at, ou correcao_em na
# falta desfeita).
class UltimasMudancas
  JANELA = 12.hours
  LIMITE = 6
  ZONA   = "America/Sao_Paulo".freeze

  def self.para(car_wash, agora: Time.current)
    new(car_wash, agora).itens
  end

  def initialize(car_wash, agora)
    @car_wash = car_wash
    @agora    = agora
  end

  def itens
    desde = @agora - JANELA
    saidas = @car_wash.appointments
                      .where(status: %w[cancelled rejected no_show])
                      .where("appointments.updated_at > ?", desde)
                      .includes(:user, :nao_atendido)
                      .order(updated_at: :desc).limit(LIMITE).to_a
    desfeitas = @car_wash.appointments
                         .where("appointments.correcao_em > ?", desde)
                         .where(status: "confirmed")
                         .includes(:user)
                         .order(correcao_em: :desc).limit(LIMITE).to_a

    (saidas.map { |a| [a.updated_at, item(a)] } + desfeitas.map { |a| [a.correcao_em, item_desfeito(a)] })
      .sort_by { |quando, _| -quando.to_f }
      .first(LIMITE)
      .map { |quando, it| it.merge(hora: hh(quando), em: quando.iso8601) }
  end

  private

  def item(a)
    pago = a.prepayment_amount.to_f
    lm   = a.disponivel?
    via  = a.pix? ? "Pix" : "cartão"
    quem = nome(a)
    hora = hh(a.scheduled_at)

    texto, detalhe, tipo =
      if a.status == "rejected"
        ["Você recusou o Last Minute de #{quem}",
         a.pix? || pago.zero? ? "nada foi cobrado" : "reserva de #{brl(pago)} desfeita no #{via}", "recusa"]
      elsif a.status == "no_show"
        ["#{quem} faltou às #{hora}", detalhe_falta(a, pago), "falta"]
      elsif a.cancelled_by_role == "client"
        if lm
          ["#{quem} desistiu do Last Minute das #{hora}", "no prazo de 2 min · #{brl(pago)} devolvidos ao cliente · vaga livre de novo", "cliente"]
        else
          ["#{quem} cancelou o horário das #{hora}",
           (pago.positive? ? "sinal de #{brl(pago)} devolvido" : "nada a estornar") + " · vaga livre de novo", "cliente"]
        end
      elsif a.cancelled_by_role.present?
        ["Horário das #{hora} de #{quem} cancelado pela loja",
         pago.positive? ? "#{brl(pago)} devolvidos ao cliente" : "nada a estornar", "loja"]
      elsif lm
        ["Last Minute de #{quem} expirou sem resposta", "nada foi cobrado", "expirou"]
      else
        ["Horário das #{hora} de #{quem} cancelado", "vaga livre de novo", "loja"]
      end

    detalhe += " · motivo: #{a.cancellation_reason.downcase}" if a.status == "rejected" && a.cancellation_reason.present?
    { id: a.id, codigo: codigo(a), texto: texto, detalhe: detalhe, tipo: tipo, lm: lm }
  end

  # Quanto fica com o lava-rápido: o pago no app menos a taxa da Loov (5% do
  # total, só no Last Minute; o sinal do comum não tem taxa). É o mesmo valor
  # que entra no faturado.
  def detalhe_falta(a, pago)
    return "nada pago no app" unless pago.positive? && a.stripe_payment_intent_id.present?
    return "#{brl(pago)} devolvidos ao cliente (Não fui atendido)" if a.nao_atendido&.contado?
    taxa = a.commission_amount.to_f
    if taxa.positive?
      "#{brl(a.receita_falta)} ficam com você (#{brl(pago)} pagos no app, menos #{brl(taxa)} da Loov e #{brl(a.taxa_pagamento)} do pagamento) · entra no faturado"
    else
      "os #{brl(pago)} do sinal ficam com você · entra no faturado"
    end
  end

  def item_desfeito(a)
    { id: a.id, codigo: codigo(a), texto: "Falta ou atendimento de #{nome(a)} desfeito (#{hh(a.scheduled_at)})",
      detalhe: "motivo: #{a.correcao_motivo}", tipo: "desfeito", lm: a.disponivel? }
  end

  # "Juliana T." — primeiro nome e inicial do último, como no card.
  def nome(a)
    partes = a.display_client.to_s.split
    partes.size > 1 ? "#{partes.first} #{partes.last[0]}." : partes.first.to_s
  end

  def codigo(a) = "LV-#{a.id.to_s.rjust(4, '0')}"
  def hh(t)     = t.in_time_zone(ZONA).strftime("%H:%M")
  def brl(v)    = format("R$ %.2f", v.to_f).tr(".", ",")
end
