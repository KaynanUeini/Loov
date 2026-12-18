require "test_helper"

# P0.4 — a Agenda mostra pendentes, histórico e o que houve com o dinheiro.
class AgendaTest < ActionDispatch::IntegrationTest
  include ActiveSupport::Testing::TimeHelpers

  setup do
    travel_to Time.zone.local(2026, 12, 18, 14, 5, 0)
    @cw      = cria_lava_rapido
    @servico = cria_servico(@cw, preco: 40)
    @cliente = cria_usuario
    sign_in @cliente
  end

  teardown { travel_back }

  def agenda
    get appointments_path(format: :json, todos: 1)
    json.index_by { |a| a["id"] }
  end

  test "Last Minute esperando aceite e Pix aceito aparecem com prazo e situação" do
    pend = cria_agendamento(@cw, @servico, @cliente, 25.minutes.from_now, status: "pending_acceptance", tipo: "disponivel",
                            acceptance_expires_at: 3.minutes.from_now, prepayment_amount: 14, price_override: 40,
                            stripe_payment_intent_id: "pi_1")
    pix = cria_agendamento(@cw, @servico, cria_usuario, 25.minutes.from_now, status: "awaiting_pix", tipo: "disponivel",
                           acceptance_expires_at: 2.minutes.from_now, prepayment_amount: 14, metodo_pagamento: "pix")
    pix.update_columns(user_id: @cliente.id)
    a = agenda
    assert_equal "Esperando o lava-rápido", a[pend.id]["status_rotulo"]
    assert_match "reservados no cartão", a[pend.id]["pagamento_texto"]
    assert a[pend.id]["expires_at"].present?
    assert_equal "Aceito · pague o Pix", a[pix.id]["status_rotulo"]

    # O app (sem todos=1) continua sem o Pix aceito, como antes.
    get appointments_path(format: :json)
    assert_not_includes json.map { |x| x["id"] }, pix.id
  end

  test "histórico: tempo esgotado no Pix não diz que algo foi reservado; tentativa recusada some" do
    exp = cria_agendamento(@cw, @servico, @cliente, 25.minutes.ago, status: "cancelled", tipo: "disponivel",
                           acceptance_expires_at: 30.minutes.ago, prepayment_amount: 14, metodo_pagamento: "pix")
    exp.update_columns(updated_at: 20.minutes.ago)
    recusada = cria_agendamento(@cw, @servico, @cliente, 1.day.from_now, status: "cancelled",
                                acceptance_expires_at: 1.hour.ago, stripe_payment_intent_id: "pi_rec", prepayment_amount: 14)
    cancelado = cria_agendamento(@cw, @servico, @cliente, 2.days.from_now, status: "cancelled",
                                 stripe_payment_intent_id: "pi_ok", prepayment_amount: 14)
    a = agenda
    assert_equal "Tempo esgotado", a[exp.id]["status_rotulo"]
    assert_match "nada foi pago", a[exp.id]["pagamento_texto"]
    assert_no_match(/reservad|liberad/, a[exp.id]["pagamento_texto"])
    assert_nil a[recusada.id]
    assert_match "estornado", a[cancelado.id]["pagamento_texto"]
  end

  test "notificação de expiração diz Tempo esgotado" do
    exp = cria_agendamento(@cw, @servico, @cliente, 25.minutes.ago, status: "cancelled", tipo: "disponivel",
                           acceptance_expires_at: 30.minutes.ago, prepayment_amount: 14, stripe_payment_intent_id: "pi_x")
    exp.update_columns(updated_at: 20.minutes.ago)
    get "/client/notifications", as: :json
    n = Array(json.is_a?(Hash) ? (json["notifications"] || json["items"]) : json).find { |x| x["appointment_id"] == exp.id }
    assert n, "notificação não encontrada: #{response.body[0, 300]}"
    assert_equal "Tempo esgotado", n["title"]
    assert_match "liberada", n["desc"]
  end
end
