require "test_helper"

# P0.2, P0.3 e P0.5 — Last Minute: duplicidade, um pedido por cliente,
# transições sob trava (aceitar x cancelar x expirar), Pix e webhook.
class LastMinuteTest < ActionDispatch::IntegrationTest
  include ActiveSupport::Testing::TimeHelpers

  LOC = { latitude: -23.5505, longitude: -46.6333 }.freeze

  setup do
    travel_to Time.zone.local(2026, 12, 18, 14, 5, 0)
    @cw      = cria_lava_rapido(capacidade: 2)
    @servico = cria_servico(@cw, duracao: 30, preco: 40)
    @cliente = cria_usuario(stripe_customer_id: "cus_teste", stripe_payment_method_id: "pm_teste")
    @slot    = @cw.last_minute_slot(Time.current, @servico)
    sign_in @cliente
  end

  teardown { travel_back }

  def pede(cw: @cw, servico: @servico, slot: nil, pagamento: "cartao")
    slot ||= cw.last_minute_slot(Time.current, servico)
    post disponivel_index_path, as: :json,
         params: LOC.merge(car_wash_id: cw.id, service_id: servico.id, slot: slot.iso8601, pagamento: pagamento)
  end

  def como_dono
    sign_in @cw.user
    yield
  ensure
    sign_in @cliente
  end

  test "pedido com cartão nasce aceitável só depois da reserva, com 3 min a partir dela" do
    assert_equal Time.zone.local(2026, 12, 18, 14, 30), @slot
    pede
    assert_response :success
    a = Appointment.find(json["appointment_id"])
    assert_equal "pending_acceptance", a.status
    assert a.stripe_payment_intent_id.present?
    assert_in_delta 180, a.acceptance_expires_at - Time.current, 2
    chamada = StripeFake.chamadas(:create_payment_intent).first
    assert_equal "reserva-lm-#{a.id}", chamada[2][:idempotency_key]
  end

  test "segunda aba na mesma vaga devolve o mesmo pedido, sem nova reserva no cartão" do
    pede
    primeiro = json["appointment_id"]
    pede
    assert_response :success
    assert_equal primeiro, json["appointment_id"]
    assert json["repeated"]
    assert_equal 1, Appointment.where(user: @cliente).count
    assert_equal 1, StripeFake.chamadas(:create_payment_intent).size
  end

  test "um Last Minute em andamento por cliente" do
    pede
    outro = cria_lava_rapido
    svc2  = cria_servico(outro)
    pede(cw: outro, servico: svc2)
    assert_response :conflict
    assert_equal "lm_ativo", json["code"]
    assert_equal 1, Appointment.where(user: @cliente).count
  end

  test "cancelar um pedido não libera vaga que outro ainda ocupa" do
    @cw.update!(capacity_per_slot: 1)
    a = cria_agendamento(@cw, @servico, cria_usuario, @slot, status: "pending_acceptance", tipo: "disponivel",
                         acceptance_expires_at: 3.minutes.from_now)
    assert_nil @cw.last_minute_slot(Time.current, @servico)&.then { |s| s == @slot ? s : nil }
    pede(slot: @slot)
    assert_response :unprocessable_entity
    # O pedido do outro cliente segue ocupando a vaga.
    assert_equal "pending_acceptance", a.reload.status
  end

  test "banco pedindo 3DS: dono não vê o pedido e confirmação tardia libera a reserva" do
    StripeFake.status_criacao = "requires_action"
    pede
    assert json["requires_action"]
    a = Appointment.find(json["appointment_id"])
    assert_equal "awaiting_payment", a.status
    como_dono do
      get owner_disponivel_acceptance_index_path, as: :json
      assert_equal [], json
    end
    travel 6.minutes
    post authorized_disponivel_path(a), as: :json
    assert_response :unprocessable_entity
    assert_equal "expired", json["code"]
    assert_equal "cancelled", a.reload.status
    assert StripeFake.chamadas(:cancel).any? { |c| c[1][0] == a.stripe_payment_intent_id }
  end

  test "cliente cancela e o dono aceita logo depois: nada é capturado" do
    pede
    a = Appointment.find(json["appointment_id"])
    patch cancel_disponivel_path(a), as: :json
    assert_response :success
    como_dono do
      patch accept_owner_disponivel_acceptance_path(a), as: :json
      assert_response :unprocessable_entity
    end
    assert_equal "cancelled", a.reload.status
    assert_empty StripeFake.chamadas(:capture)
    assert StripeFake.chamadas(:cancel).any?
  end

  test "dono aceita e o cliente tenta cancelar depois dos 2 minutos: aceite vale" do
    pede
    a = Appointment.find(json["appointment_id"])
    como_dono do
      patch accept_owner_disponivel_acceptance_path(a), as: :json
      assert_response :success
    end
    travel 121.seconds
    patch cancel_disponivel_path(a), as: :json
    assert_response :unprocessable_entity
    assert_equal "prazo_encerrado", json["code"]
    assert_equal "confirmed", a.reload.status
    assert_equal 1, StripeFake.chamadas(:capture).size
  end

  test "aceite sem a reserva do cartão feita é recusado" do
    a = cria_agendamento(@cw, @servico, @cliente, @slot, status: "pending_acceptance", tipo: "disponivel",
                         acceptance_expires_at: 3.minutes.from_now, prepayment_amount: 14, metodo_pagamento: "cartao")
    assert_not a.accept!
    assert_match "reservado", a.erro_aceite
    assert_equal "pending_acceptance", a.reload.status
  end

  test "aceite nos segundos finais x expiração: só um vence" do
    pede
    a = Appointment.find(json["appointment_id"])
    travel 181.seconds
    assert_not a.accept!
    assert Appointment.find(a.id).expire!
    assert_equal "cancelled", a.reload.status
    assert_empty StripeFake.chamadas(:capture)
  end

  test "limpeza de expirados não derruba reserva já aceita" do
    pede
    a = Appointment.find(json["appointment_id"])
    assert a.accept!
    a.update_columns(acceptance_expires_at: 1.minute.ago) # resto de dado antigo
    travel 5.minutes
    Appointment.expire_stale_disponivel_acceptances!
    assert_equal "confirmed", a.reload.status
  end

  test "dois aceites do Pix geram um código só" do
    pede(pagamento: "pix")
    a = Appointment.find(json["appointment_id"])
    assert_equal "pending_acceptance", a.status
    assert a.accept!
    assert_not Appointment.find(a.id).accept!
    assert_equal 1, StripeFake.chamadas(:create_pix_intent).size
    assert_equal "pix-#{a.id}", StripeFake.chamadas(:create_pix_intent).first[2][:idempotency_key]
    assert_equal "awaiting_pix", a.reload.status
  end

  test "recarregar a página recupera o pedido em andamento (espera e Pix)" do
    get ativo_disponivel_index_path, as: :json
    assert_nil json["pedido"]
    pede(pagamento: "pix")
    id = json["appointment_id"]
    get ativo_disponivel_index_path, as: :json
    assert_equal id, json["pedido"]["id"]
    assert_equal "pending_acceptance", json["pedido"]["status"]
    assert_in_delta 180, json["pedido"]["seconds"], 2
    Appointment.find(id).accept!
    get ativo_disponivel_index_path, as: :json
    assert_equal "awaiting_pix", json["pedido"]["status"]
    patch cancel_disponivel_path(id), as: :json
    get ativo_disponivel_index_path, as: :json
    assert_nil json["pedido"]
  end

  test "webhook: Pix pago depois do cancelamento estorna uma vez, mesmo com evento repetido" do
    pede(pagamento: "pix")
    a = Appointment.find(json["appointment_id"])
    a.accept!
    a.reload.desistir!
    intent = OpenStruct.new(id: a.stripe_payment_intent_id, amount: (a.prepayment_amount * 100).round, currency: "brl")
    evento = OpenStruct.new(id: "evt_1", type: "payment_intent.succeeded", livemode: false, data: OpenStruct.new(object: intent))
    StripeService.stub(:teste?, true) do
      Stripe::Webhook.stub(:construct_event, evento) do
        2.times { post "/webhooks/stripe", params: "{}", headers: { "CONTENT_TYPE" => "application/json" } }
      end
    end
    assert_response :success
    assert_equal 1, StripeFake.chamadas(:refund).size
    assert_equal 1, StripeEvento.where(event_id: "evt_1").count
  end

  test "webhook: Pix com valor diferente não confirma o pedido" do
    pede(pagamento: "pix")
    a = Appointment.find(json["appointment_id"])
    a.accept!
    intent = OpenStruct.new(id: a.reload.stripe_payment_intent_id, amount: 1, currency: "brl")
    evento = OpenStruct.new(id: "evt_2", type: "payment_intent.succeeded", livemode: false, data: OpenStruct.new(object: intent))
    StripeService.stub(:teste?, true) do
      Stripe::Webhook.stub(:construct_event, evento) do
        post "/webhooks/stripe", params: "{}", headers: { "CONTENT_TYPE" => "application/json" }
      end
    end
    assert_equal "awaiting_pix", a.reload.status
  end
end
