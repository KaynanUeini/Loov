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

  # Resposta da Open-Meteo já no formato que PrevisaoTempo.interpretar devolve.
  def previsao(chuva_amanha: 85)
    horas = (0..47).to_h do |i|
      t = Time.zone.local(2026, 12, 18) + i.hours
      [t.strftime("%Y-%m-%dT%H:00"), t.hour >= 16 && t.hour <= 18 ? 70 : 10]
    end
    PrevisaoTempo.interpretar(
      "current" => { "temperature_2m" => 26.6, "weather_code" => 2 },
      "hourly"  => { "time" => horas.keys, "precipitation_probability" => horas.values },
      "daily"   => { "time" => %w[2026-12-18 2026-12-19 2026-12-20], "weather_code" => [2, 63, 0],
                     "temperature_2m_max" => [30.2, 22.4, 29], "temperature_2m_min" => [19, 17, 18],
                     "precipitation_probability_max" => [70, chuva_amanha, 5] }
    )
  end

  test "tempo: agora, chuva hora a hora a partir da hora atual e os próximos dias" do
    t = PainelLateral.para(@cw, tempo: previsao)[:tempo]
    assert_equal "Vila Mariana", t[:local]
    assert_equal 27, t[:temperatura]
    assert_equal "Parcialmente nublado", t[:condicao]
    assert_equal 10, t[:horas].size
    assert_equal "13h", t[:horas].first[:hora]
    assert t[:horas].first[:agora]
    assert_equal "Chuva a partir das 16h", t[:titulo]
    assert_equal %w[Amanhã Domingo], t[:dias].map { |d| d[:nome] }
    assert_equal 85, t[:dias].first[:chuva]
  end

  test "tempo: o aviso da Hora Off só com ela e o extra de chuva ligados" do
    assert_nil PainelLateral.para(@cw, tempo: previsao)[:tempo][:aviso]

    @cw.update_columns(hora_off_enabled: true, hora_off_chuva_enabled: true)
    aviso = PainelLateral.para(@cw, tempo: previsao)[:tempo][:aviso]
    assert_match "Hoje a chance de chuva passa de 70%", aviso
    assert_match "+5% de desconto", aviso

    @cw.update_columns(hora_off_chuva_enabled: false)
    assert_nil PainelLateral.para(@cw, tempo: previsao)[:tempo][:aviso]
  end

  test "tempo: sem previsão o bloco explica o motivo" do
    @cw.update_columns(latitude: nil, longitude: nil)
    t = PainelLateral.para(@cw, tempo: nil)[:tempo]
    assert_equal "sem_local", t[:indisponivel]
    assert_equal "/car_washes/#{@cw.id}/manage", t[:link]

    @cw.update_columns(latitude: -23.58, longitude: -46.63)
    t = PainelLateral.para(@cw, tempo: nil)[:tempo]
    assert_equal "falhou", t[:indisponivel]
    assert_nil t[:link]
  end

  test "vagas: do próximo horário até fechar, com ocupação, cheio e próximo livre" do
    cria_agendamento(@cw, @svc, @cli, Time.zone.local(2026, 12, 18, 13, 30))
    cria_agendamento(@cw, @svc, @cli, Time.zone.local(2026, 12, 18, 13, 30))
    cria_agendamento(@cw, @svc, @cli, Time.zone.local(2026, 12, 18, 14, 0))
    cria_agendamento(@cw, @svc, @cli, Time.zone.local(2026, 12, 18, 14, 0), status: "cancelled") # não ocupa

    v = PainelLateral.para(@cw, tempo: nil)[:vagas]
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
    v = PainelLateral.para(@cw, tempo: nil)[:vagas]
    # Sexta à tarde é "forte" no padrão; 13h é almoço, que na sexta é normal.
    assert v[:linhas].none? { |l| l[:tag] == "pico" }

    travel_to Time.zone.local(2026, 12, 18, 23, 30)
    assert_equal({ aberto: false, motivo: "Expediente encerrado" }, PainelLateral.para(@cw, tempo: nil)[:vagas])
  end

  test "amanhã: total, valor previsto, last minute e primeiro horário" do
    cria_agendamento(@cw, @svc, @cli, Time.zone.local(2026, 12, 19, 10, 0))
    cria_agendamento(@cw, @svc, @cli, Time.zone.local(2026, 12, 19, 8, 30), tipo: "disponivel", price_override: 32)
    cria_agendamento(@cw, @svc, @cli, Time.zone.local(2026, 12, 19, 9, 0), status: "cancelled")

    a = PainelLateral.para(@cw, tempo: previsao)[:amanha]
    assert_equal "sáb 19 dez", a[:rotulo]
    assert_equal 2, a[:total]
    assert_equal 72.0, a[:valor]
    assert_equal 1, a[:lm]
    assert_equal "08:30", a[:primeiro]
    assert_equal 85, a[:chuva]
    refute a[:fechado]
  end

  test "endpoint: só o dono" do
    PrevisaoTempo.stub(:para, nil) do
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
end
