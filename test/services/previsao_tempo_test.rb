require "test_helper"
require_relative "../support/weatherapi_fixture"

# Previsão da WeatherAPI.com: leitura da resposta, falha fechada e o extra de
# chuva da Hora Off (PrevisaoChuva), que usa a mesma previsão.
class PrevisaoTempoTest < ActiveSupport::TestCase
  include WeatherapiFixture
  include ActiveSupport::Testing::TimeHelpers

  Resposta = Struct.new(:code, :body) do
    def is_a?(klass) = (klass == Net::HTTPSuccess ? code == "200" : super)
  end

  setup do
    @cw = cria_lava_rapido(capacidade: 1, abre: 8, fecha: 18)
    @cw.update_columns(latitude: -23.5874, longitude: -46.6345)
    @cache_antigo = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
  end

  teardown { Rails.cache = @cache_antigo }

  # Roda o bloco com a chave configurada e a "rede" devolvendo a resposta dada.
  def com_weatherapi(resposta, chave: "chave-teste")
    chamadas = []
    http = Object.new
    http.define_singleton_method(:get) { |caminho| chamadas << caminho; resposta }
    ENV.stub(:[], ->(k) { k == "WEATHERAPI_KEY" ? chave : nil }) do
      Net::HTTP.stub(:start, ->(*_a, **_k, &b) { b.call(http) }) { yield chamadas }
    end
  end

  test "interpreta horas, dias e condição" do
    p = PrevisaoTempo.interpretar(weatherapi_json)
    assert_equal({ temperatura: 27, codigo: 1003, dia: true }, p[:agora])
    assert_equal 70, p[:horas]["2026-12-18T16:00"]
    assert_equal 10, p[:horas]["2026-12-19T16:00"]
    assert_equal %w[2026-12-18 2026-12-19 2026-12-20], p[:dias].map { |d| d[:data] }
    assert_equal({ data: "2026-12-19", codigo: 1189, max: 22, min: 17, chuva: 85, mm: 12.5 }, p[:dias][1])
  end

  test "resposta sem os campos esperados vira nil" do
    assert_nil PrevisaoTempo.interpretar({ "current" => {} })
    assert_nil PrevisaoTempo.interpretar({ "current" => { "temp_c" => 20 }, "forecast" => { "forecastday" => [] } })
  end

  test "busca pela coordenada arredondada e guarda por 1 hora" do
    com_weatherapi(Resposta.new("200", weatherapi_json.to_json)) do |chamadas|
      2.times { assert_equal 85, PrevisaoTempo.para(@cw)[:dias][1][:chuva] }
      assert_equal 1, chamadas.size
      assert_match "q=-23.59%2C-46.63", chamadas.first
      assert_match "days=3", chamadas.first
    end
  end

  test "sem chave, sem coordenada ou com erro da WeatherAPI devolve nil" do
    com_weatherapi(Resposta.new("200", weatherapi_json.to_json), chave: nil) do |chamadas|
      assert_nil PrevisaoTempo.para(@cw)
      assert_empty chamadas
    end
    com_weatherapi(Resposta.new("403", '{"error":{"code":2008,"message":"API key has been disabled."}}')) do
      assert_nil PrevisaoTempo.para(@cw)
    end
    @cw.update_columns(latitude: nil, longitude: nil)
    com_weatherapi(Resposta.new("200", weatherapi_json.to_json)) do |chamadas|
      assert_nil PrevisaoTempo.para(@cw)
      assert_empty chamadas
    end
  end

  test "Hora Off: chuva provável no dia a partir de 70%" do
    com_weatherapi(Resposta.new("200", weatherapi_json(chuva_hoje: 69, chuva_amanha: 70).to_json)) do
      refute PrevisaoChuva.provavel?(@cw, Date.new(2026, 12, 18))
      assert PrevisaoChuva.provavel?(@cw, Date.new(2026, 12, 19))
      refute PrevisaoChuva.provavel?(@cw, Date.new(2026, 12, 25)) # fora da previsão
    end
  end

  test "a previsão guarda o total de chuva do dia pro histórico da IA" do
    travel_to Time.zone.local(2026, 12, 18, 13, 10) do
      com_weatherapi(Resposta.new("200", weatherapi_json.to_json)) { PrevisaoTempo.para(@cw) }
    end
    linha = ChuvaDiaria.find_by(latitude: -23.59, longitude: -46.63, data: Date.new(2026, 12, 18))
    assert_equal [3.2, "previsao"], [linha.chuva_mm.to_f, linha.fonte]
  end

  test "Hora Off: sem previsão, nunca soma o extra" do
    com_weatherapi(Resposta.new("429", "{}")) do
      refute PrevisaoChuva.provavel?(@cw, Date.new(2026, 12, 19))
    end
  end
end
