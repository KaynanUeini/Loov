require "test_helper"

# Taxa Loov (confirmada em 18/12): 5% do total do Last Minute, descontada da
# parte paga no app. O Financeiro do dono mostra a conta às claras.
class TaxaLoovTest < ActionDispatch::IntegrationTest
  include ActiveSupport::Testing::TimeHelpers

  setup do
    travel_to Time.zone.local(2026, 12, 18, 16, 0, 0)
    @cw = cria_lava_rapido
    @svc = cria_servico(@cw, preco: 100)
    quando = Time.zone.local(2026, 12, 18, 10, 0)
    cria_agendamento(@cw, @svc, cria_usuario, quando, status: "attended", tipo: "disponivel",
                     prepayment_amount: 35, commission_amount: 5)
    cria_agendamento(@cw, @svc, cria_usuario, quando + 1.hour, status: "attended")
    sign_in @cw.user
  end

  teardown { travel_back }

  test "Financeiro traz taxa, pago no app e o líquido do app" do
    get owner_financial_tracking_path(format: :json, period: "month")
    assert_response :success
    fee = json["operation"]["loov_fee"]
    assert_equal 5, fee["pct"]
    assert_equal 5.0, fee["total"]
    assert_equal 35.0, fee["prepaid"]
    # Cartão: 3,99% de R$ 35 + R$ 0,39 = R$ 1,79, pago pelo lava-rápido.
    assert_equal 1.79, fee["payment"]
    assert_equal 28.21, fee["net_app"]
  end

  test "taxa do pagamento estimada pelo meio: cartão e Pix" do
    assert_equal 1.79, Appointment.estimar_taxa_pagamento(35, "cartao")
    assert_equal 0.42, Appointment.estimar_taxa_pagamento(35, "pix")
    assert_equal 0.0,  Appointment.estimar_taxa_pagamento(0.4, "cartao")
    pix = cria_agendamento(@cw, @svc, cria_usuario, Time.zone.local(2026, 12, 18, 12, 0), status: "attended",
                           tipo: "disponivel", prepayment_amount: 35, commission_amount: 5)
    pix.metodo_pagamento = "pix"
    pix.save!(validate: false)
    assert_equal 0.42, pix.reload.taxa_pagamento.to_f
  end

  test "faturado do dono desconta a taxa da Loov e a do pagamento" do
    get owner_financial_tracking_path(format: :json, period: "month")
    # Last Minute: 100 − 5 − 1,79; comum: 100.
    assert_equal 193.21, json["operation"]["revenue"]
  end

  test "taxa real do Stripe substitui a estimada" do
    lm = Appointment.find_by(appointment_type: "disponivel")
    lm.update_columns(stripe_payment_intent_id: "pi_teste")
    bt = Stripe::BalanceTransaction.construct_from(id: "txn_1", fee: 168)
    intent = Stripe::PaymentIntent.construct_from(id: "pi_teste", latest_charge: Stripe::Charge.construct_from(id: "ch_1", balance_transaction: bt))
    lm.registrar_taxa_real!(intent)
    lm.reload
    assert_equal 1.68, lm.taxa_pagamento.to_f
    assert lm.taxa_pagamento_real?
    # Depois de real, mudar o valor não volta pra estimativa.
    lm.prepayment_amount = 36
    lm.save!(validate: false)
    assert_equal 1.68, lm.reload.taxa_pagamento.to_f
  end

  test "sem resposta do Stripe a estimativa fica" do
    lm = Appointment.find_by(appointment_type: "disponivel")
    lm.update_columns(stripe_payment_intent_id: "pi_teste")
    Stripe::PaymentIntent.stub(:retrieve, ->(*) { raise Stripe::APIConnectionError, "fora do ar" }) do
      lm.registrar_taxa_real!
    end
    assert_equal 1.79, lm.reload.taxa_pagamento.to_f
    refute lm.taxa_pagamento_real?
  end

  test "agendamento comum não entra na taxa" do
    Appointment.where(appointment_type: "disponivel").delete_all
    get owner_financial_tracking_path(format: :json, period: "month")
    assert_equal 0.0, json["operation"]["loov_fee"]["total"]
  end
end
