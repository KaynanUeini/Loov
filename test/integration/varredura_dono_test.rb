require "test_helper"

# Varredura do dono (25/12): capacidade do dia, agenda anterior, a conta do
# Last Minute às claras e as telas de senha no desenho do Entrar.
class VarreduraDonoTest < ActionDispatch::IntegrationTest
  include ActiveSupport::Testing::TimeHelpers

  setup do
    travel_to Time.zone.local(2026, 12, 18, 16, 0, 0) # sexta
    @cw   = cria_lava_rapido(capacidade: 2, abre: 8, fecha: 20)
    @svc  = cria_servico(@cw, preco: 100)
    @cli  = cria_usuario(full_name: "Ana Souza")
    @hoje = Time.zone.local(2026, 12, 18, 10, 0)
  end

  teardown { travel_back }

  # ── Capacidade ──
  test "a página do lava-rápido traz a capacidade de hoje, não a geral" do
    @cw.operating_hours.find_by(day_of_week: 5).update!(capacity: 12)
    get car_wash_path(@cw, format: :json)
    assert_response :success
    assert_equal 12, json["capacity_today"]
    assert_equal 2, json["capacity_per_slot"]
  end

  # ── Agenda ──
  test "anteriores: atendidos, faltas e sem resposta, do mais novo ao mais antigo" do
    cria_agendamento(@cw, @svc, @cli, @hoje - 1.day, status: "attended")
    cria_agendamento(@cw, @svc, @cli, @hoje - 2.days, status: "no_show")
    cria_agendamento(@cw, @svc, @cli, @hoje - 3.days, status: "confirmed")
    cria_agendamento(@cw, @svc, @cli, @hoje - 4.days, status: "cancelled")
    cria_agendamento(@cw, @svc, @cli, @hoje, status: "attended")
    cria_agendamento(@cw, @svc, @cli, @hoje - 45.days, status: "attended")
    sign_in @cw.user

    get owner_car_wash_appointments_path(format: :json, ver: "anteriores")
    assert_response :success
    assert_equal %w[2026-12-17 2026-12-16 2026-12-15], json["groups"].map { |g| g["date"] }
    assert_equal "ONTEM", json["groups"].first["label"]
    assert_equal 3, json["total"]
    assert_equal({ "attended" => 1, "no_show" => 1, "services_total" => 100.0 }, json["summary"])
    assert json["has_more"]

    get owner_car_wash_appointments_path(format: :json, ver: "anteriores", days: 60)
    assert_equal 4, json["total"]
    assert_not json["has_more"]
  end

  test "anteriores não mostra agendamento de outro lava-rápido nem o faturamento ao atendente" do
    outro = cria_lava_rapido
    cria_agendamento(outro, cria_servico(outro), @cli, @hoje - 1.day, status: "attended")
    cria_agendamento(@cw, @svc, @cli, @hoje - 1.day, status: "attended")
    atendente = cria_usuario(role: "attendant")
    vincula_atendente(atendente)
    sign_in atendente

    get owner_car_wash_appointments_path(format: :json, ver: "anteriores")
    assert_response :success
    assert_equal 1, json["total"]
    assert_not json["summary"].key?("services_total")
  end

  # ── Financeiro ──
  test "a base da taxa é o valor cheio dos pedidos, faltas pagas inclusive" do
    lm_atendido_e_falta
    sign_in @cw.user
    get owner_financial_tracking_path(format: :json, period: "month")
    fee = json["operation"]["loov_fee"]
    assert_equal 200.0, fee["gross"]
    assert_equal 1, fee["no_shows"]
    assert_in_delta fee["gross"] * 0.05, fee["total"], 0.01
    assert_in_delta fee["gross"] * 0.35, fee["prepaid"], 0.01
  end

  test "pedido por pedido soma o mesmo que o resumo, e só o dono vê" do
    lm_atendido_e_falta
    sign_in @cw.user
    get owner_financial_tracking_path(format: :json, period: "month")
    fee = json["operation"]["loov_fee"]
    get "/owner/financial_tracking/last_minute", params: { period: "month" }, as: :json
    assert_response :success
    lista = json["orders"]
    assert_equal 2, lista.size
    assert_equal [true, false], lista.map { |o| o["no_show"] }
    { "gross" => "total", "total" => "loov", "prepaid" => "prepaid", "payment" => "payment", "net_app" => "net_app" }.each do |resumo, item|
      assert_in_delta fee[resumo], lista.sum { |o| o[item] }, 0.01, resumo
    end

    sign_out @cw.user
    atendente = cria_usuario(role: "attendant")
    vincula_atendente(atendente)
    sign_in atendente
    get "/owner/financial_tracking/last_minute", params: { period: "month" }, as: :json
    assert_response :forbidden
  end

  # ── Telas de senha ──
  test "esqueci a senha e nova senha usam o desenho do Entrar" do
    get new_user_password_path
    assert_response :success
    assert_select "form#lx-senha-form input[name='user[email]']"
    assert_select ".lx-stage"

    token = @cli.send(:set_reset_password_token)
    get edit_user_password_path(reset_password_token: token)
    assert_select "form#lx-senha-form input[name='user[password_confirmation]']"
    put user_password_path, params: { user: { reset_password_token: token, password: "outra12345", password_confirmation: "nada" } }
    assert_select ".loov-auth-flash--erro"
    put user_password_path, params: { user: { reset_password_token: token, password: "outra12345", password_confirmation: "outra12345" } }
    assert_response :redirect
    sign_out @cli
    put user_password_path, params: { user: { reset_password_token: token, password: "outra12345", password_confirmation: "outra12345" } }
    assert_select ".loov-auth-flash--erro", /venceu ou já foi usado/
    assert @cli.reload.valid_password?("outra12345")
  end

  private

  def vincula_atendente(atendente)
    AttendantInvitation.create!(car_wash: @cw, inviter: @cw.user, attendant: atendente, status: "accepted",
                                email: atendente.email, token: SecureRandom.hex(8))
  end

  def lm_atendido_e_falta
    cria_agendamento(@cw, @svc, @cli, @hoje, status: "attended", tipo: "disponivel", prepayment_amount: 35, commission_amount: 5)
    cria_agendamento(@cw, @svc, cria_usuario, @hoje + 1.hour, status: "no_show", tipo: "disponivel", prepayment_amount: 35, commission_amount: 5,
                     stripe_payment_intent_id: "pi_falta")
  end
end
