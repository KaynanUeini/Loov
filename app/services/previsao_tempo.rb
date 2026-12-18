require "net/http"

# Tempo no bairro do lava-rápido, pra terceira coluna do painel do dono:
# temperatura agora, chance de chuva hora a hora e os próximos dias. Vem da
# Open-Meteo (gratuita, sem chave), a mesma fonte da PrevisaoChuva, que decide
# o extra de desconto da Hora Off.
#
# Só informa: nada no preço depende daqui. Sem coordenada, sem rede ou com
# resposta estranha, devolve nil e o painel simplesmente não mostra o bloco.
class PrevisaoTempo
  URL      = "https://api.open-meteo.com/v1/forecast".freeze
  VALIDADE = 1.hour
  TIMEOUT  = 3
  DIAS     = 3

  # Código WMO da Open-Meteo → texto e ícone (Font Awesome).
  CONDICOES = [
    [[0],                    "Céu limpo",            "fa-sun"],
    [[1, 2],                 "Parcialmente nublado", "fa-cloud-sun"],
    [[3],                    "Nublado",              "fa-cloud"],
    [[45, 48],               "Neblina",              "fa-smog"],
    [[51, 53, 55, 56, 57],   "Garoa",                "fa-cloud-rain"],
    [[61, 63, 65, 66, 67],   "Chuva",                "fa-cloud-showers-heavy"],
    [[80, 81, 82],           "Pancadas de chuva",    "fa-cloud-showers-heavy"],
    [[71, 73, 75, 77, 85, 86], "Neve",               "fa-snowflake"],
    [[95, 96, 99],           "Tempestade",           "fa-cloud-bolt"]
  ].freeze

  def self.para(car_wash)
    unless car_wash.has_valid_coordinates?
      Rails.logger.info("[PrevisaoTempo] #{car_wash.id}: sem coordenada, previsão não buscada")
      return nil
    end

    # skip_nil: consulta que falhou não fica guardada, a próxima tenta de novo.
    Rails.cache.fetch(chave(car_wash), expires_in: VALIDADE, skip_nil: true) { buscar(car_wash) }
  rescue => e
    Rails.logger.warn("[PrevisaoTempo] #{car_wash.id}: #{e.class}: #{e.message}")
    nil
  end

  # Coordenada arredondada (~1 km) e hora cheia: lava-rápidos vizinhos dividem
  # a consulta, e a hora da previsão não fica velha.
  def self.chave(car_wash)
    "previsao_tempo:#{car_wash.latitude.to_f.round(2)}:#{car_wash.longitude.to_f.round(2)}:#{Time.current.strftime('%Y%m%d%H')}"
  end

  # { agora: { temperatura:, codigo: },
  #   horas: { "2026-12-18T13:00" => 10, ... },   # chance de chuva (%)
  #   dias:  [{ data: "2026-12-18", codigo:, max:, min:, chuva: }, ...] }
  def self.buscar(car_wash)
    uri = URI(URL)
    uri.query = URI.encode_www_form(
      latitude:      car_wash.latitude.to_f.round(4),
      longitude:     car_wash.longitude.to_f.round(4),
      current:       "temperature_2m,weather_code",
      hourly:        "precipitation_probability",
      daily:         "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max",
      timezone:      "America/Sao_Paulo",
      forecast_days: DIAS
    )
    resposta = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: TIMEOUT, read_timeout: TIMEOUT) do |http|
      http.get(uri.request_uri)
    end
    unless resposta.is_a?(Net::HTTPSuccess)
      Rails.logger.warn("[PrevisaoTempo] #{car_wash.id}: Open-Meteo respondeu #{resposta.code}: #{resposta.body.to_s[0, 200]}")
      return nil
    end

    dados = interpretar(JSON.parse(resposta.body))
    Rails.logger.warn("[PrevisaoTempo] #{car_wash.id}: resposta da Open-Meteo sem os campos esperados") unless dados
    dados
  end

  # Separado da busca pra dar pra testar sem rede.
  def self.interpretar(json)
    atual  = json.fetch("current", {})
    horario = json.fetch("hourly", {})
    diario  = json.fetch("daily", {})
    return nil if atual["temperature_2m"].nil? || Array(diario["time"]).empty?

    {
      agora: { temperatura: atual["temperature_2m"].to_f.round, codigo: atual["weather_code"].to_i },
      horas: Array(horario["time"]).zip(Array(horario["precipitation_probability"])).to_h { |t, p| [t, p.to_i] },
      dias:  Array(diario["time"]).each_with_index.map do |data, i|
        { data: data,
          codigo: Array(diario["weather_code"])[i].to_i,
          max: Array(diario["temperature_2m_max"])[i].to_f.round,
          min: Array(diario["temperature_2m_min"])[i].to_f.round,
          chuva: Array(diario["precipitation_probability_max"])[i].to_i }
      end
    }
  end

  def self.condicao(codigo)
    achada = CONDICOES.find { |codigos, _, _| codigos.include?(codigo.to_i) }
    achada ? { texto: achada[1], icone: achada[2] } : { texto: "Tempo variável", icone: "fa-cloud-sun" }
  end
end
