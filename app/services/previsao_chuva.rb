# "Vai chover neste dia, no bairro do lava-rápido?" — pro extra de desconto da
# Hora Off. Usa a mesma previsão do painel (PrevisaoTempo, WeatherAPI.com),
# guardada por 1 hora: uma consulta serve as duas coisas.
#
# Falha fechada: sem coordenada, sem chave, sem rede ou com resposta estranha,
# a resposta é não. O pior caso de errar pra menos é o desconto normal da Hora
# Off; o de errar pra mais seria dar desconto que o dono não queria.
class PrevisaoChuva
  LIMITE = 70 # % de chance de chuva no dia a partir da qual conta

  def self.provavel?(car_wash, dia)
    previsao = PrevisaoTempo.para(car_wash)
    return false unless previsao

    dia_previsto = previsao[:dias].find { |d| d[:data] == dia.iso8601 }
    dia_previsto.present? && dia_previsto[:chuva].to_i >= LIMITE
  rescue => e
    Rails.logger.warn("[PrevisaoChuva] #{car_wash.id}: #{e.class}: #{e.message}")
    false
  end
end
