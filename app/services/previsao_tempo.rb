require "net/http"

# Previsão do tempo no bairro do lava-rápido, pela WeatherAPI.com (plano
# gratuito, que permite uso comercial; chave em WEATHERAPI_KEY). Uma consulta
# serve as duas pontas:
#   • a terceira coluna do painel do dono (PainelLateral): temperatura agora,
#     chance de chuva hora a hora e os próximos dias;
#   • o extra de desconto da Hora Off em dia de chuva (PrevisaoChuva).
#
# Antes vinha da Open-Meteo, mas o plano gratuito de lá é só para uso não
# comercial e o limite é por endereço de internet: no Render, dividido com
# outros sites, ele se esgotava e a resposta era 429.
#
# Falha fechada: sem chave, sem coordenada, sem rede ou com resposta estranha,
# devolve nil. O painel mostra "Previsão indisponível" e a Hora Off fica sem
# o extra (nunca dá desconto que o dono não queria).
class PrevisaoTempo
  URL      = "https://api.weatherapi.com/v1/forecast.json".freeze
  VALIDADE = 1.hour
  TIMEOUT  = 4
  DIAS     = 3

  # Código de condição da WeatherAPI → texto e ícone (Font Awesome).
  # De noite, céu limpo e parcialmente nublado ganham a lua.
  CONDICOES = [
    [[1000],                                   "Céu limpo",              "fa-sun",                 "fa-moon"],
    [[1003],                                   "Parcialmente nublado",   "fa-cloud-sun",           "fa-cloud-moon"],
    [[1006, 1009],                             "Nublado",                "fa-cloud",               nil],
    [[1030, 1135, 1147],                       "Neblina",                "fa-smog",                nil],
    [[1063],                                   "Possibilidade de chuva", "fa-cloud-rain",          nil],
    [[1072, 1150, 1153, 1168, 1171],           "Garoa",                  "fa-cloud-rain",          nil],
    [[1180, 1183, 1186, 1189, 1192, 1195],     "Chuva",                  "fa-cloud-showers-heavy", nil],
    [[1240, 1243, 1246],                       "Pancadas de chuva",      "fa-cloud-showers-heavy", nil],
    [[1087, 1273, 1276, 1279, 1282],           "Tempestade",             "fa-cloud-bolt",          nil],
    [[1066, 1069, 1114, 1117, 1198, 1201, 1204, 1207, 1210, 1213, 1216, 1219, 1222, 1225,
      1237, 1249, 1252, 1255, 1258, 1261, 1264], "Neve ou granizo",      "fa-snowflake",           nil]
  ].freeze

  # { agora: { temperatura:, codigo:, dia: true/false },
  #   horas: { "2026-12-18T13:00" => 10, ... },   # chance de chuva (%) na hora
  #   dias:  [{ data: "2026-12-18", codigo:, max:, min:, chuva: }, ...] }
  def self.para(car_wash)
    unless car_wash.has_valid_coordinates?
      Rails.logger.info("[PrevisaoTempo] #{car_wash.id}: sem coordenada, previsão não buscada")
      return nil
    end
    if chave_api.blank?
      Rails.logger.warn("[PrevisaoTempo] WEATHERAPI_KEY não configurada")
      return nil
    end

    # skip_nil: consulta que falhou não fica guardada, a próxima tenta de novo.
    Rails.cache.fetch(chave(car_wash), expires_in: VALIDADE, skip_nil: true) { buscar(car_wash) }
  rescue => e
    Rails.logger.warn("[PrevisaoTempo] #{car_wash.id}: #{e.class}: #{e.message}")
    nil
  end

  def self.chave_api
    ENV["WEATHERAPI_KEY"]
  end

  # Coordenada arredondada (~1 km) e hora cheia: lava-rápidos vizinhos dividem
  # a consulta, e a hora da previsão não fica velha.
  def self.chave(car_wash)
    "previsao_tempo:weatherapi:#{car_wash.latitude.to_f.round(2)}:#{car_wash.longitude.to_f.round(2)}:#{Time.current.strftime('%Y%m%d%H')}"
  end

  def self.buscar(car_wash)
    uri = URI(URL)
    uri.query = URI.encode_www_form(
      key:    chave_api,
      q:      "#{car_wash.latitude.to_f.round(2)},#{car_wash.longitude.to_f.round(2)}",
      days:   DIAS,
      aqi:    "no",
      alerts: "no"
    )
    resposta = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: TIMEOUT, read_timeout: TIMEOUT) do |http|
      http.get(uri.request_uri)
    end
    unless resposta.is_a?(Net::HTTPSuccess)
      # A mensagem de erro da WeatherAPI não traz a chave; só o código e o motivo.
      Rails.logger.warn("[PrevisaoTempo] #{car_wash.id}: WeatherAPI respondeu #{resposta.code}: #{resposta.body.to_s[0, 200]}")
      return nil
    end

    dados = interpretar(JSON.parse(resposta.body))
    if dados
      Rails.logger.info("[PrevisaoTempo] #{car_wash.id}: previsão ok (#{dados[:dias].size} dias, #{dados[:horas].size} horas)")
      guardar_chuva_de_hoje(car_wash, dados)
    else
      Rails.logger.warn("[PrevisaoTempo] #{car_wash.id}: resposta da WeatherAPI sem os campos esperados")
    end
    dados
  end

  # O total previsto pro dia entra no histórico da análise de IA (ChuvaDiaria)
  # até o medido daquele dia chegar pelo gatilho diário.
  def self.guardar_chuva_de_hoje(car_wash, dados)
    hoje = dados[:dias].find { |d| d[:data] == Date.current.iso8601 }
    return unless hoje && !hoje[:mm].nil?

    lat, lng = ChuvaDiaria.ponto(car_wash)
    ChuvaDiaria.registrar!(lat, lng, Date.current, hoje[:mm], "previsao")
  rescue => e
    Rails.logger.warn("[PrevisaoTempo] #{car_wash.id}: não guardou a chuva do dia: #{e.message}")
  end

  # Separado da busca pra dar pra testar sem rede. As horas da WeatherAPI vêm
  # no fuso do lugar ("2026-12-18 13:00"), o mesmo do lava-rápido.
  def self.interpretar(json)
    atual = json["current"] || {}
    dias  = Array(json.dig("forecast", "forecastday"))
    return nil if atual["temp_c"].nil? || dias.empty?

    horas = {}
    dias.each do |d|
      Array(d["hour"]).each do |h|
        next if h["time"].blank?
        horas[h["time"].to_s.tr(" ", "T")[0, 13] + ":00"] = h["chance_of_rain"].to_i
      end
    end

    {
      agora: { temperatura: atual["temp_c"].to_f.round, codigo: atual.dig("condition", "code").to_i, dia: atual["is_day"].to_i == 1 },
      horas: horas,
      dias:  dias.map do |d|
        dia = d["day"] || {}
        { data:   d["date"].to_s,
          codigo: dia.dig("condition", "code").to_i,
          max:    dia["maxtemp_c"].to_f.round,
          min:    dia["mintemp_c"].to_f.round,
          chuva:  dia["daily_chance_of_rain"].to_i,
          mm:     dia["totalprecip_mm"]&.to_f }
      end
    }
  end

  def self.condicao(codigo, dia: true)
    achada = CONDICOES.find { |codigos, *| codigos.include?(codigo.to_i) }
    return { texto: "Tempo variável", icone: "fa-cloud-sun" } unless achada

    { texto: achada[1], icone: (!dia && achada[3]) || achada[2] }
  end
end
