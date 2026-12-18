require "test_helper"

# P0.7 (opção B, decidida em 18/12): o cliente pode desistir de um Last Minute
# aceito em até 2 minutos depois do aceite (ou do Pix pago), com o valor pago
# devolvido inteiro e o dono avisado. Depois disso, não cancela pelo app.
class DesistenciaLastMinuteTest < ActionDispatch::IntegrationTest
  include ActiveSupport::Testing::TimeHelpers

  LOC = { latitude: -23.5505, longitude: -46.6333 }.freeze

  setup do
    travel_to Time.zone.local(2026, 12, 18, 14, 5, 0)
    @cw      = cria_lava_rapido(capacidade: 1)
    @servico = cria_servico(@cw, duracao: 30, preco: 40)
    @cliente = cria_usuario(stripe_customer_id: "cus_teste", stripe_payment_method_id: "pm_teste")
    sign_in @cliente
    @pushes = []
    pushes = @pushes
    ExpoPushNotifier.class_eval { define_method(:notify_user) { |u, **kw| pushes << [u.id, kw]; true } }
  end

  teardown do
    travel_back
    ExpoPushNotifier.class_eval { define_method(:notify_user) { |*| true } }
  end

  def pede_e_aceita(pagamento: "cartao")
    slot = @cw.last_minute_slot(Time.current, @servico)
    post disponivel_index_path, as: :json,
         params: LOC.merge(car_wash_id: @cw.id, service_id: @servico.id, slot: slot.iso8601, pagamento: pagamento)
    a = Appointment.find(json["appointment_id"])
    assert a.accept!
    a.confirmar_pix! if pagamento == "pix"
    a.reload
  end

  test "cartão: desistir dentro dos 2 minutos cancela, estorna e avisa o dono" do
    a = pede_e_aceita
    assert_equal "confirmed", a.status
    assert a.confirmado_em.present?

    assert_equal a.confirmado_em + 2.minutes, a.arrependimento_ate

    travel 100.seconds
    @pushes.clear
    patch cancel_disponivel_path(a), as: :json
    assert_response :success
    assert_equal "cancelled", json["status"]
    assert_equal "ok", json["refund"].to_s
    a.reload
    assert_equal "cancelled", a.status
    assert_equal "client", a.cancelled_by_role
    assert StripeFake.chamadas(:refund).any? || StripeFake.chamadas(:cancel).any?
    dono = @pushes.find { |id, _| id == @cw.user_id }
    assert dono, "dono deveria receber push"
    assert_equal "Cliente desistiu do Last Minute", dono[1][:title]
  end

  test "depois dos 2 minutos: 422 prazo_encerrado, nada estornado" do
    a = pede_e_aceita
    travel 2.minutes + 1.second
    assert_nil a.reload.arrependimento_ate
    patch cancel_disponivel_path(a), as: :json
    assert_response :unprocessable_entity
    assert_equal "prazo_encerrado", json["code"]
    assert_equal "confirmed", a.reload.status
    assert_empty StripeFake.chamadas(:refund)
  end

  test "Pix: o prazo conta do pagamento, não do aceite" do
    slot = @cw.last_minute_slot(Time.current, @servico)
    post disponivel_index_path, as: :json,
         params: LOC.merge(car_wash_id: @cw.id, service_id: @servico.id, slot: slot.iso8601, pagamento: "pix")
    a = Appointment.find(json["appointment_id"])
    assert a.accept!
    travel 150.seconds # pagou o Pix 2,5 min depois do aceite
    assert a.reload.confirmar_pix!
    travel 60.seconds
    patch cancel_disponivel_path(a), as: :json
    assert_response :success
    assert_equal "cancelled", a.reload.status
  end

  test "a vaga volta pra agenda e a central do dono mostra a desistência" do
    a = pede_e_aceita
    patch cancel_disponivel_path(a), as: :json
    assert_response :success
    sign_in @cw.user
    get owner_notifications_path, as: :json
    n = json.find { |x| x["id"] == "cliente_cancelou-#{a.id}" }
    assert n
    assert_equal "Cliente desistiu do Last Minute", n["title"]
    # Capacidade 1: a vaga está livre de novo.
    assert_equal a.scheduled_at, @cw.last_minute_slot(Time.current, @servico)
  end

  test "agendamento comum cancelado pelo cliente registra quem cancelou e avisa o dono" do
    quando = Time.zone.local(2026, 12, 19, 10, 0)
    a = cria_agendamento(@cw, @servico, @cliente, quando)
    delete cancel_appointment_path(a), as: :json
    assert_response :success
    a.reload
    assert_equal "cancelled", a.status
    assert_equal "client", a.cancelled_by_role
    assert_equal @cliente.id, a.cancelled_by_id
    assert(@pushes.any? { |id, kw| id == @cw.user_id && kw[:title] == "Cliente cancelou um horário" })
  end
end
