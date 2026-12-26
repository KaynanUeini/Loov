require "test_helper"
require_relative "../support/weatherapi_fixture"

# Histórico de chuva da Loov (ChuvaDiaria) pra análise de IA: guarda o medido
# pela WeatherAPI.com, completa o que falta e conta os dias de chuva.
class HistoricoChuvaTest < ActiveSupport::TestCase
  include WeatherapiFixture

  HOJE = Date.new(2026, 12, 19)

  Resposta = Struct.new(:code, :body) do
    def is_a?(klass) = (klass == Net::HTTPSuccess ? code == "200" : super)
  end

  setup do
    @cw = cria_lava_rapido(capacidade: 1, abre: 8, fecha: 18)
    @cw.update_columns(latitude: -23.5874, longitude: -46.6345)
  end

  # Roda o bloco com a chave configurada e uma "rede" falsa: o dia pedido
  # (dt=) vira a resposta que `resposta_do_dia` devolver. Devolve os dias pedidos.
  def com_historico(resposta_do_dia, chave: "chave-teste")
    pedidos = []
    http = Object.new
    http.define_singleton_method(:get) do |caminho|
      dia = Date.parse(caminho[/dt=([\d-]+)/, 1])
      pedidos << dia
      resposta_do_dia.call(dia)
    end
    ENV.stub(:[], ->(k) { k == "WEATHERAPI_KEY" ? chave : nil }) do
      Net::HTTP.stub(:start, ->(*_a, **_k, &b) { b.call(http) }) { yield }
    end
    pedidos
  end

  def medido(mm_por_dia)
    ->(dia) { Resposta.new("200", weatherapi_historico_json(dia, mm_por_dia.call(dia)).to_json) }
  end

  def registra(dia, mm, fonte = "historico")
    ChuvaDiaria.registrar!(-23.59, -46.63, dia, mm, fonte)
  end

  test "completa o que falta até onde o plano deixa e conta dias com mais de 5 mm" do
    # Plano (suposto) com só 7 dias de histórico: o 8º dia pra trás é recusado.
    resposta = lambda do |dia|
      if dia >= HOJE - 7
        medido(->(d) { d.day.even? ? 8.0 : 1.0 }).call(dia)
      else
        Resposta.new("400", '{"error":{"code":1008,"message":"API key is limited to get history data."}}')
      end
    end
    h = nil
    pedidos = com_historico(resposta) { h = HistoricoChuva.ultimos_30_dias(@cw, hoje: HOJE) }

    assert_equal 8, pedidos.size # os 7 que vieram e o primeiro recusado; depois para
    assert_equal 7, h[:dias_com_dado]
    assert_equal [HOJE - 7, HOJE - 1], [h[:inicio], h[:fim]]
    assert_equal (1..7).count { |i| (HOJE - i).day.even? }, h[:dias_de_chuva]
  end

  test "não busca de novo o que já tem medido e usa o previsto enquanto falta o medido" do
    (1..30).each { |i| registra(HOJE - i, i <= 10 ? 9.0 : 0.0) }
    registra(HOJE - 1, 2.0, "previsao") # previsto não troca o medido
    h = nil
    pedidos = com_historico(medido(->(_) { 0.0 })) { h = HistoricoChuva.ultimos_30_dias(@cw, hoje: HOJE) }

    assert_empty pedidos
    assert_equal [30, 10, 90.0], [h[:dias_com_dado], h[:dias_de_chuva], h[:total_chuva_mm]]
    assert_equal "historico", ChuvaDiaria.find_by(data: HOJE - 1).fonte
  end

  test "com menos de 7 dias, ou sem chave, a análise fica sem clima" do
    pedidos = com_historico(medido(->(_) { 1.0 }), chave: nil) do
      assert_nil HistoricoChuva.ultimos_30_dias(@cw, hoje: HOJE)
    end
    assert_empty pedidos

    (1..6).each { |i| registra(HOJE - i, 1.0) }
    com_historico(->(_) { Resposta.new("400", "{}") }) do
      assert_nil HistoricoChuva.ultimos_30_dias(@cw, hoje: HOJE)
    end
  end

  test "gatilho diário: grava todos os pontos, mesmo mais que um lote" do
    12.times { |i| cria_lava_rapido(capacidade: 1, abre: 8, fecha: 18).update_columns(latitude: -22.0 - i * 0.1, longitude: -47.0) }
    total = CarWash.pluck(:latitude, :longitude).map { |la, lo| [la.to_f.round(2), lo.to_f.round(2)] }.uniq.size
    pedidos = com_historico(medido(->(_) { 1.0 })) do
      assert_equal total, HistoricoChuva.registrar_ontem!(hoje: HOJE)
    end
    assert_operator total, :>, HistoricoChuva::LOTE
    assert_equal total, pedidos.size
  end

  test "gatilho diário: grava ontem medido uma vez por ponto" do
    vizinho = cria_lava_rapido(capacidade: 1, abre: 8, fecha: 18)
    vizinho.update_columns(latitude: -23.5899, longitude: -46.6311) # mesmo ponto arredondado
    pedidos = com_historico(medido(->(_) { 6.4 })) do
      assert_equal 1, HistoricoChuva.registrar_ontem!(hoje: HOJE)
      assert_equal 0, HistoricoChuva.registrar_ontem!(hoje: HOJE) # já tem
    end
    assert_equal [HOJE - 1], pedidos
    linha = ChuvaDiaria.find_by(latitude: -23.59, longitude: -46.63, data: HOJE - 1)
    assert_equal [6.4, "historico"], [linha.chuva_mm.to_f, linha.fonte]
  end

  test "análise de IA: perfil proporcional quando o histórico ainda é curto" do
    (1..10).each { |i| registra(HOJE - i, i <= 6 ? 12.0 : 0.0) } # 6 de 10 dias = 60%
    clima = nil
    travel_to(HOJE.in_time_zone.change(hour: 9)) do
      com_historico(->(_) { Resposta.new("400", "{}") }) do
        clima = AiInsightsService.new(@cw).send(:fetch_climate, @cw)
      end
    end
    assert_equal [6, 10, "muito_chuvoso"], clima.values_at(:dias_de_chuva_ultimos_30_dias, :dias_com_dado, :perfil_clima)
  end

  include ActiveSupport::Testing::TimeHelpers
end
