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
    assert_equal 30.0, fee["net_app"]
  end

  test "agendamento comum não entra na taxa" do
    Appointment.where(appointment_type: "disponivel").delete_all
    get owner_financial_tracking_path(format: :json, period: "month")
    assert_equal 0.0, json["operation"]["loov_fee"]["total"]
  end
end
