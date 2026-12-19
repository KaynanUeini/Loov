# Quanto choveu num dia, num ponto (~1 km). Alimentado pela WeatherAPI.com:
#   • "historico": o que foi medido (history.json), gravado pelo gatilho diário
#     e completado na hora da análise de IA;
#   • "previsao": o total previsto pro dia, gravado a cada consulta de previsão
#     (serve enquanto o histórico daquele dia não chega).
# O medido nunca é trocado pelo previsto.
class ChuvaDiaria < ApplicationRecord
  self.table_name = "chuva_diaria"

  FONTES = %w[historico previsao].freeze
  validates :fonte, inclusion: { in: FONTES }

  def self.ponto(car_wash)
    [car_wash.latitude.to_f.round(2), car_wash.longitude.to_f.round(2)]
  end

  def self.registrar!(lat, lng, data, chuva_mm, fonte)
    linha = find_or_initialize_by(latitude: lat.to_f.round(2), longitude: lng.to_f.round(2), data: data)
    return linha if linha.persisted? && linha.fonte == "historico" && fonte == "previsao"

    linha.update!(chuva_mm: chuva_mm.to_f.round(1), fonte: fonte)
    linha
  rescue ActiveRecord::RecordNotUnique
    retry
  end
end
