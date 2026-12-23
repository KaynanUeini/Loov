require "test_helper"

# Falta paga (19/12): o cliente pagou no app e não veio. O que ele pagou fica
# com o lava-rápido, menos a taxa da Loov (5% do total, só no Last Minute; o
# sinal do comum não tem taxa), e entra no faturado. Se o "Não fui atendido"
# devolveu o dinheiro, sai.
class FaltaPagaTest < ActionDispatch::IntegrationTest
  include ActiveSupport::Testing::TimeHelpers

  setup do
    travel_to Time.zone.local(2026, 12, 18, 16, 0, 0)
    @cw  = cria_lava_rapido
    @svc = cria_servico(@cw, preco: 52)
    hoje = Time.zone.local(2026, 12, 18, 11, 0)
    # Last Minute de R$ 52 no cartão: 18,20 no app, 2,60 da Loov e 1,12 do
    # pagamento → 14,48 pro dono.
    @lm = cria_agendamento(@cw, @svc, cria_usuario, hoje, status: "no_show", tipo: "disponivel",
                           prepayment_amount: 18.20, commission_amount: 2.60, stripe_payment_intent_id: "pi_lm")
    # Comum com sinal de R$ 10: fica inteiro.
    cria_agendamento(@cw, @svc, cria_usuario, hoje + 1.hour, status: "no_show",
                     prepayment_amount: 10, stripe_payment_intent_id: "pi_sinal")
    # Falta sem nada pago: não muda o faturado.
    cria_agendamento(@cw, @svc, cria_usuario, hoje + 2.hours, status: "no_show")
    sign_in @cw.user
  end

  teardown { travel_back }

  test "faturado de hoje do painel soma as faltas pagas" do
    get owner_checkins_today_path, as: :json
    assert_response :success
    assert_equal 24.48, json["summary"]["revenue_today"]
    assert_equal 2, json["summary"]["no_show_paid"]["count"]
  end

  test "Financeiro soma as faltas pagas e a taxa da falta do Last Minute" do
    get owner_financial_tracking_path(format: :json, period: "month")
    assert_response :success
    assert_equal 24.48, json["kpis"]["revenue"]
    assert_equal 24.48, json["operation"]["no_show_paid"]["revenue"]
    assert_equal 0, json["operation"]["attended"]
    assert_equal 2.6, json["operation"]["loov_fee"]["total"]
  end

  test "Financeiro diz os meses sem custo e a soma do realizado fecha" do
    cria_agendamento(@cw, @svc, cria_usuario, Time.zone.local(2026, 12, 18, 9, 0), status: "attended")
    get owner_financial_tracking_path(format: :json, period: "month")
    op = json["operation"]
    assert_equal 1, op["attended"]
    # atendimentos + faltas pagas = realizado
    assert_in_delta json["kpis"]["revenue"], op["revenue"] + op["no_show_paid"]["revenue"], 0.01
    assert_equal [{ "ano" => 2026, "mes" => 12, "rotulo" => "dezembro de 2026" }], json["kpis"]["costs"]["sem_custos"]

    @cw.monthly_costs.create!(year: 2026, month: 12, rent: 1000)
    get owner_financial_tracking_path(format: :json, period: "month")
    assert_equal [], json["kpis"]["costs"]["sem_custos"]
  end

  test "painel do site separa lavagens e faltas pagas no faturado de hoje" do
    get root_path
    assert_response :success
    assert_includes response.body, "de lavagens · R$ 24,48 de 2 faltas pagas"
  end

  test "relatório separa as faltas dos atendimentos" do
    s = FinancialReport.new(car_wash: @cw, start_date: Date.new(2026, 12, 1), end_date: Date.new(2026, 12, 31),
                            period: "month", period_label: "Dezembro", compare: false).data[:summary]
    assert_equal 24.48, s[:revenue]
    assert_equal 2, s[:no_show_count]
    assert_equal 0, s[:attended_count]
    assert_equal 3.72, s[:commission] # Loov 2,60 + pagamento 1,12
  end

  test "relatório dá nome à reserva do Last Minute e ao sinal" do
    canais = FinancialReport.new(car_wash: @cw, start_date: Date.new(2026, 12, 1), end_date: Date.new(2026, 12, 31),
                                 period: "month", period_label: "Dezembro", compare: false).data[:revenue_by_channel]
    assert_equal({ "Reserva Last Minute · falta" => 14.48, "Sinal · falta" => 10.0 },
                 canais.to_h { |c| [c[:label], c[:net]] })
  end

  test "mensagem da falta diz o que fica com o lava-rápido, já sem a taxa" do
    item = UltimasMudancas.para(@cw).find { |i| i[:id] == @lm.id }
    assert_includes item[:detalhe], "R$ 14,48 ficam com você"
    assert_includes item[:detalhe], "menos R$ 2,60 da Loov"
  end

  test "falta devolvida pelo Não fui atendido sai do faturado" do
    NaoAtendido.new(appointment: @lm, user: @lm.user, car_wash: @cw, status: "confirmado",
                    contado_em: Time.current, prazo_em: Time.current).save!(validate: false)
    get owner_checkins_today_path, as: :json
    assert_equal 10.0, json["summary"]["revenue_today"]
  end
end
