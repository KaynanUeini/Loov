require "net/http"

# Dias de chuva nos últimos 30 dias, pra análise de IA (AiInsightsService).
#
# Antes vinha do arquivo histórico da Open-Meteo, mas o plano gratuito de lá
# não permite uso comercial e, no Render, o limite se esgotava. Agora a Loov
# guarda o próprio histórico (ChuvaDiaria) com dados da WeatherAPI.com:
#   • o gatilho diário grava o dia anterior medido de cada ponto (registrar_ontem!);
#   • cada consulta de previsão grava o total previsto do dia (PrevisaoTempo);
#   • na análise, os dias que faltarem são buscados no histórico da WeatherAPI,
#     até onde o plano gratuito deixar.
class HistoricoChuva
  URL        = "https://api.weatherapi.com/v1/history.json".freeze
  TIMEOUT    = 4
  JANELA     = 30  # dias olhados pra trás
  MINIMO     = 7   # com menos dias que isso, a análise fica sem clima
  LOTE       = 8   # consultas ao mesmo tempo no gatilho diário
  DIA_CHUVOSO_MM = 5.0 # mesmo critério de antes: mais de 5 mm no dia

  # { dias_com_dado:, dias_de_chuva:, total_chuva_mm:, inicio:, fim: } ou nil
  def self.ultimos_30_dias(car_wash, hoje: Date.current)
    return nil unless car_wash.has_valid_coordinates?

    lat, lng = ChuvaDiaria.ponto(car_wash)
    periodo  = (hoje - JANELA)..(hoje - 1)
    completar!(lat, lng, periodo)

    dias = ChuvaDiaria.where(latitude: lat, longitude: lng, data: periodo).order(:data).to_a
    return nil if dias.size < MINIMO

    { dias_com_dado:  dias.size,
      dias_de_chuva:  dias.count { |d| d.chuva_mm.to_f > DIA_CHUVOSO_MM },
      total_chuva_mm: dias.sum { |d| d.chuva_mm.to_f }.round(1),
      inicio:         dias.first.data,
      fim:            dias.last.data }
  end

  # Gatilho diário: grava o dia de ontem (medido) de cada ponto com lava-rápido.
  def self.registrar_ontem!(hoje: Date.current, limite: 15.seconds)
    return 0 if PrevisaoTempo.chave_api.blank?

    fim_do_prazo = Time.current + limite
    ontem  = hoje - 1
    pontos = CarWash.where.not(latitude: nil).where.not(longitude: nil)
                    .where.not(latitude: 0).where.not(longitude: 0)
                    .pluck(:latitude, :longitude)
                    .map { |la, lo| [la.to_f.round(2), lo.to_f.round(2)] }.uniq
    ja_tem = ChuvaDiaria.where(data: ontem, fonte: "historico").pluck(:latitude, :longitude)
                        .map { |la, lo| [la.to_f, lo.to_f] }.to_set
    gravados = 0
    # Um de cada vez não cabia no prazo, e os últimos pontos ficavam sem o dia.
    # Só a consulta vai em paralelo; a gravação é uma por vez.
    pontos.reject { |p| ja_tem.include?(p) }.each_slice(LOTE) do |lote|
      break if Time.current > fim_do_prazo

      lote.map { |lat, lng| Thread.new { [lat, lng, buscar_dia(lat, lng, ontem)] } }.map(&:value).each do |lat, lng, mm|
        gravados += 1 if mm && ChuvaDiaria.registrar!(lat, lng, ontem, mm, "historico")
      end
    end
    gravados
  end

  # Busca no histórico da WeatherAPI os dias do período que ainda não temos.
  # Para no primeiro dia que o plano não alcança (os mais antigos).
  def self.completar!(lat, lng, periodo)
    return if PrevisaoTempo.chave_api.blank?

    temos = ChuvaDiaria.where(latitude: lat, longitude: lng, data: periodo, fonte: "historico").pluck(:data).to_set
    periodo.to_a.reverse.each do |dia|
      next if temos.include?(dia)

      mm = buscar_dia(lat, lng, dia)
      break if mm.nil?

      ChuvaDiaria.registrar!(lat, lng, dia, mm, "historico")
    end
  end

  # Chuva medida (mm) num dia, ou nil se a WeatherAPI não deu.
  def self.buscar_dia(lat, lng, dia)
    uri = URI(URL)
    uri.query = URI.encode_www_form(key: PrevisaoTempo.chave_api, q: "#{lat},#{lng}", dt: dia.iso8601)
    resposta = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: TIMEOUT, read_timeout: TIMEOUT) do |http|
      http.get(uri.request_uri)
    end
    unless resposta.is_a?(Net::HTTPSuccess)
      Rails.logger.info("[HistoricoChuva] #{lat},#{lng} #{dia}: WeatherAPI respondeu #{resposta.code}: #{resposta.body.to_s[0, 160]}")
      return nil
    end

    mm = JSON.parse(resposta.body).dig("forecast", "forecastday", 0, "day", "totalprecip_mm")
    mm.nil? ? nil : mm.to_f
  rescue => e
    Rails.logger.warn("[HistoricoChuva] #{lat},#{lng} #{dia}: #{e.class}: #{e.message}")
    nil
  end
end
