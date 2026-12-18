require "test_helper"

# Terceira coluna do painel do dono (computador com espaço sobrando): Tempo no
# bairro, Vagas livres no resto do dia e Amanhã. Só informa; nada muda preço.
class PainelLateralTest < ActionDispatch::IntegrationTest
  include ActiveSupport::Testing::TimeHelpers

  setup do
    travel_to Time.zone.local(2026, 12, 18, 13, 10, 0) # sexta, 13:10
    @cw  = cria_lava_rapido(capacidade: 2, abre: 8, fecha: 15, bairro: "Vila Mariana")
    @svc = cria_servico(@cw, preco: 40)
    @cli = cria_usuario(full_name: "Juliana Torres")
  end

  teardown { travel_back }

  test "tempo: só a coordenada arredondada e o bairro (o navegador busca a previsão)" do
    @cw.update_columns(latitude: -23.58712, longitude: -46.63488)
    t = PainelLateral.para(@cw)[:tempo]
    assert_equal({ lat: -23.59, lng: -46.63, local: "Vila Mariana" }, t)
  end

  test "tempo: sem localização o bloco explica e leva pro Meu negócio" do
    @cw.update_columns(latitude: nil, longitude: nil)
    t = PainelLateral.para(@cw)[:tempo]
    assert_equal "sem_local", t[:indisponivel]
    assert_equal "/car_washes/#{@cw.id}/manage", t[:link]
  end

  test "vagas: do próximo horário até fechar, com ocupação, cheio e próximo livre" do
    cria_agendamento(@cw, @svc, @cli, Time.zone.local(2026, 12, 18, 13, 30))
    cria_agendamento(@cw, @svc, @cli, Time.zone.local(2026, 12, 18, 13, 30))
    cria_agendamento(@cw, @svc, @cli, Time.zone.local(2026, 12, 18, 14, 0))
    cria_agendamento(@cw, @svc, @cli, Time.zone.local(2026, 12, 18, 14, 0), status: "cancelled") # não ocupa

    v = PainelLateral.para(@cw)[:vagas]
    assert v[:aberto]
    # Fecha 15:59: o último horário de 30 min que cabe inteiro é 15:00.
    assert_equal %w[13:30 14:00 14:30 15:00], v[:linhas].map { |l| l[:hora] }
    assert_equal [2, 1, 0], v[:linhas].first(3).map { |l| l[:ocupados] }
    assert_equal "cheio", v[:linhas].first[:tag]
    assert_equal 2, v[:linhas].first[:capacidade]
    assert_equal "14:00", v[:proximo_livre]
  end

  test "vagas: Hora Off e Pico só com a regra ligada; expediente encerrado" do
    @cw.update_columns(hora_off_enabled: true)
    v = PainelLateral.para(@cw)[:vagas]
    # Sexta à tarde é "forte" no padrão; 13h é almoço, que na sexta é normal.
    assert v[:linhas].none? { |l| l[:tag] == "pico" }

    travel_to Time.zone.local(2026, 12, 18, 23, 30)
    assert_equal({ aberto: false, motivo: "Expediente encerrado" }, PainelLateral.para(@cw)[:vagas])
  end

  test "amanhã: total, valor previsto e primeiro horário" do
    cria_agendamento(@cw, @svc, @cli, Time.zone.local(2026, 12, 19, 10, 0))
    cria_agendamento(@cw, @svc, @cli, Time.zone.local(2026, 12, 19, 8, 30), price_override: 32)
    cria_agendamento(@cw, @svc, @cli, Time.zone.local(2026, 12, 19, 9, 0), status: "cancelled")

    a = PainelLateral.para(@cw)[:amanha]
    assert_equal "sáb 19 dez", a[:rotulo]
    assert_equal 2, a[:total]
    assert_equal 72.0, a[:valor]
    refute a.key?(:lm)
    assert_equal "08:30", a[:primeiro]
    assert_equal "2026-12-19", a[:data]
    refute a[:fechado]
  end

  test "endpoint: só o dono" do
    sign_in @cw.user
    get owner_painel_lateral_path, as: :json
    assert_response :success
    assert json.key?("vagas")
    assert json.key?("amanha")

    atendente = cria_usuario(role: "attendant")
    AttendantInvitation.create!(car_wash: @cw, inviter: @cw.user, attendant: atendente, status: "accepted",
                                email: atendente.email, token: SecureRandom.hex(8))
    sign_in atendente
    get owner_painel_lateral_path, as: :json
    assert_response :forbidden
  end
end
