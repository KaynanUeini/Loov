require "test_helper"

# Simulador de receita do Financeiro do admin: os números reais do Last
# Minute nos últimos 30 dias (ticket, parceiros, Pix, devolvidas) e a taxa
# que a Loov de fato recebeu, pra conferir a conta.
class SimuladorAdminTest < ActionDispatch::IntegrationTest
  include ActiveSupport::Testing::TimeHelpers

  setup do
    travel_to Time.zone.local(2026, 12, 18, 16, 0, 0)
    @cw  = cria_lava_rapido
    @svc = cria_servico(@cw, preco: 40)
    quando = 3.days.ago
    lm = ->(status, pix: false, **extra) {
      cria_agendamento(@cw, @svc, cria_usuario, quando, status: status, tipo: "disponivel",
                       prepayment_amount: 14, commission_amount: 2, stripe_payment_intent_id: "pi_#{SecureRandom.hex(3)}",
                       confirmado_em: quando - 1.hour, metodo_pagamento: pix ? "pix" : "cartao", **extra)
    }
    lm.("attended"); lm.("attended", pix: true); lm.("no_show")
    lm.("cancelled", cancelled_by_role: "client") # desistiu nos 2 min: devolvido
    # Pedido recusado (nunca cobrado) não entra.
    cria_agendamento(@cw, @svc, cria_usuario, quando, status: "rejected", tipo: "disponivel", prepayment_amount: 14)
    sign_in cria_usuario(role: "admin")
  end

  teardown { travel_back }

  test "traz os números reais do Last Minute" do
    get admin_financial_simulador_path, as: :json
    assert_response :success
    d = json
    assert_equal 4, d["cobrados"]
    assert_equal 1, d["devolvidos"]
    assert_equal 1, d["parceiros"]
    assert_equal 40.0, d["ticket"]
    assert_equal 25.0, d["pix_pct"]
    assert_equal 25.0, d["devol_pct"]
    assert_equal 5.0, d["taxa_pct"]
    assert_equal 35.0, d["app_pct"]
    assert_equal 6.0, d["taxa_recebida"] # 2 atendidos + 1 falta paga
    assert_equal false, d["suficiente"]
  end

  test "só o admin vê" do
    sign_out :user
    sign_in cria_usuario
    get admin_financial_simulador_path, as: :json
    assert_not_equal 200, response.status
  end
end
