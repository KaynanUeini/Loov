require "test_helper"

# Cliente restrito por faltas (o comum pede sinal) continua podendo cancelar
# o agendamento comum até 2 h antes, com o sinal devolvido. Depois disso a
# API recusa com o horário do prazo.
class CancelarComSinalTest < ActionDispatch::IntegrationTest
  setup do
    @cw  = cria_lava_rapido
    @svc = cria_servico(@cw, preco: 40)
    @cli = cria_usuario(stripe_customer_id: "cus_teste", stripe_payment_method_id: "pm_teste")
    2.times { |i| cria_agendamento(@cw, @svc, @cli, (10 + i).days.ago, status: "no_show") }
    sign_in @cli
  end

  def agenda(dia)
    post car_wash_appointments_path(@cw), as: :json,
         params: { appointment: { car_wash_id: @cw.id, service_id: @svc.id, date: dia.iso8601, time: "10:00" } }
    Appointment.find(json["appointment_id"])
  end

  test "restrito agenda com sinal e cancela com o sinal de volta" do
    assert_equal :sinal, @cli.reload.restricao_agendamento&.dig(:tipo)
    a = agenda((Time.current.in_time_zone("America/Sao_Paulo") + 2.days).to_date)
    assert_equal "confirmed", a.status
    assert_equal 14.0, a.prepayment_amount.to_f

    get appointments_path, as: :json
    item = json.find { |x| x["id"] == a.id }
    assert_equal "regular", item["appointment_type"]
    assert_equal 14.0, item["deposit"]

    delete cancel_appointment_path(a), as: :json
    assert_response :success
    assert_equal "ok", json["refund"].to_s
    assert_equal "cancelled", a.reload.status
    assert StripeFake.chamadas(:refund).any?
  end

  test "a menos de 2 h a API recusa e diz até quando dava" do
    a = cria_agendamento(@cw, @svc, @cli, 90.minutes.from_now, prepayment_amount: 14, stripe_payment_intent_id: "pi_x")
    delete cancel_appointment_path(a), as: :json
    assert_response :unprocessable_entity
    assert_match "Prazo de cancelamento encerrou", json["error"]
    assert_equal "confirmed", a.reload.status
  end
end
